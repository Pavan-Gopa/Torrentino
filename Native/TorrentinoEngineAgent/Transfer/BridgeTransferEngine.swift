// Layer: EngineAgent (Transfer).
// Role: production TransferEngine conformance over the WP-04 EngineCoordinator
// bridge. Settings and torrent mutations are routed through this actor rather
// than being acknowledged by the in-memory coordinator. Per-torrent live status is derived from the bridge's alert stream
// (the bridge exposes no dedicated per-torrent status call): the latest
// progress/state per torrent id is cached between drains so the pump sees a
// stable picture even though drainAlerts consumes the queue.
// Must-not: hold C++ pointers, block on the bridge forever (EngineCoordinator
// bounds calls), or invent numbers — alert.error degrades the record health.
// Invariants: engineID is the bridge torrent id (v1 info-hash hex); start()
// is idempotent; remove() maps to the two-phase prepare+commit removal.

import Foundation
import TorrentinoIPC
import TorrentinoDomain

public actor BridgeTransferEngine: TransferEngine {
    private let coordinator: EngineCoordinator
    private var started = false
    private var statusCache = ByteBoundedStatusCache()
    private var lastProjectedStatuses: [String: TransferTorrentStatus] = [:]
    private var savePathsByTorrentID: [String: String] = [:]
    private var resourceBudget = EngineResourceBudget.balanced
    private var activeSettings = EngineSettings.default

    public init(coordinator: EngineCoordinator) {
        self.coordinator = coordinator
    }

    public var isStarted: Bool {
        started
    }

    public var currentResourceBudget: EngineResourceBudget {
        resourceBudget
    }

    public func start(configuration: EngineSettings? = nil) async throws {
        try await start(configuration: configuration, sessionState: nil)
    }

    public func start(configuration: EngineSettings?, sessionState: Data?) async throws {
        guard !started else { return }
        // Bridge defaults: ephemeral loopback port, DHT off (WP-01 hermetic).
        let bridgeConfiguration: SessionConfigurationDTO
        if let configuration {
            activeSettings = configuration
            bridgeConfiguration = EngineCoordinator.sessionConfiguration(
                for: configuration,
                budget: resourceBudget,
                sessionState: sessionState
            )
        } else {
            bridgeConfiguration = Self.defaultSessionConfiguration(for: resourceBudget)
        }
        do {
            _ = try await coordinator.start(configuration: bridgeConfiguration)
        } catch EngineCoordinatorError.alreadyStarted {
            // Underlying EngineCoordinator was already started
        }
        started = true
    }

    public func saveSessionState() async throws -> Data {
        do {
            return try await coordinator.saveSessionState().sessionState
        } catch {
            throw Self.mappedBridgeError(error, operation: "saveSessionState")
        }
    }

    public func torrentTrackers(torrentID: String) async throws -> [TrackerEntry] {
        let rows = try await coordinator.torrentTrackers(torrentID: torrentID)
        var urlIndicesByTier: [Int: Int] = [:]
        return rows.map { row in
            let urlIndex = urlIndicesByTier[row.tier, default: 0]
            urlIndicesByTier[row.tier] = urlIndex + 1
            let status = TrackerStatus(rawValue: row.status) ?? .updating
            let message = row.message?.isEmpty == true ? nil : row.message
            return TrackerEntry(
                url: row.url,
                status: status,
                seeds: max(0, row.seeds),
                peers: max(0, row.peers),
                message: message,
                tierIndex: row.tier,
                urlIndex: urlIndex
            )
        }
    }

    public func torrentPeers(torrentID: String) async throws -> [PeerEntry] {
        let rows = try await coordinator.torrentPeers(torrentID: torrentID)
        return rows.map { row in
            PeerEntry(
                peerID: row.peerID,
                ipAddress: row.ipAddress,
                port: row.port,
                clientName: row.clientName?.isEmpty == true ? nil : row.clientName,
                downloadBytesPerSec: max(0, row.downloadRate),
                uploadBytesPerSec: max(0, row.uploadRate),
                progress: min(1, max(0, row.progress)),
                isSeed: row.isSeed
            )
        }
    }

    public func fileProgress(torrentID: String) async throws -> [Int64] {
        try await coordinator.fileProgress(torrentID: torrentID)
    }

    public func apply(settings: EngineSettings) async throws {
        do {
            activeSettings = settings
            try await coordinator.apply(configuration: EngineCoordinator.sessionConfiguration(
                for: settings,
                budget: resourceBudget
            ))
            statusCache.removeAll()
            lastProjectedStatuses.removeAll()
            savePathsByTorrentID.removeAll()
            started = true
        } catch {
            started = false
            throw Self.mappedBridgeError(error, operation: "applySettings")
        }
    }

    public func apply(resourceBudget: EngineResourceBudget) async throws {
        self.resourceBudget = resourceBudget
        statusCache.setByteLimit(resourceBudget.cacheBytes)
        guard started else { return }
        do {
            try await coordinator.apply(configuration: EngineCoordinator.sessionConfiguration(
                for: activeSettings,
                budget: resourceBudget
            ))
        } catch {
            throw Self.mappedBridgeError(error, operation: "applyResourceBudget")
        }
    }

    public func restart(configuration: EngineSettings? = nil) async throws {
        await coordinator.shutdown()
        started = false
        statusCache.removeAll()
        lastProjectedStatuses.removeAll()
        try await start(configuration: configuration ?? activeSettings)
    }

    public func add(specification: AddSpecificationDTO) async throws -> AddResultDTO {
        try await coordinator.add(specification: specification)
    }

    public func pause(torrentID: String) async throws {
        try await coordinator.pause(torrentID: torrentID)
    }

    public func resume(torrentID: String) async throws {
        try await coordinator.resume(torrentID: torrentID)
    }

    public func recheck(torrentID: String) async throws {
        try await coordinator.recheck(torrentID: torrentID)
    }

    public func requestResumeData(torrentID: String) async throws -> Data {
        do {
            return try await coordinator.requestResumeData(torrentID: torrentID).resumeData
        } catch {
            throw Self.mappedBridgeError(error, operation: "requestResumeData")
        }
    }

    public func remove(torrentID: String) async throws {
        // WP-10 (Gate 6): the bridge is delete-free — never ask the engine to
        // delete payload bytes. Payload cleanup is the coordinator's
        // manifest-scoped Trash (see handleCommitRemoval).
        let token = try await coordinator.prepareRemoval(torrentID: torrentID)
        _ = try await coordinator.commitRemoval(token: token)
        savePathsByTorrentID.removeValue(forKey: torrentID)
    }

    /// WP-10: async storage move via the bridge (bounded wait, dont_replace).
    public func moveStorage(torrentID: String, destinationPath: String) async throws {
        do {
            try await coordinator.moveStorage(torrentID: torrentID, destinationPath: destinationPath)
        } catch {
            throw Self.mappedBridgeError(error, operation: "moveStorage")
        }
    }

    public func setLimits(torrentID: String, limits: TorrentinoIPC.TransferLimits) async throws {
        do {
            try await coordinator.setLimits(torrentID: torrentID, limits: limits)
        } catch {
            throw Self.mappedBridgeError(error, operation: "setLimits")
        }
    }

    /// WP22.D5 (ADR-022): forwards the complete metainfo-ordered priority
    /// vector to the native bridge. The bridge's bounded read-back barrier is
    /// what makes the acknowledgement truthful for the durable record.
    public func setFileSelection(torrentID: String, priorities: [UInt8]) async throws {
        do {
            try await coordinator.setFilePriorities(torrentID: torrentID, priorities: priorities)
        } catch {
            throw Self.mappedBridgeError(error, operation: "setFileSelection")
        }
    }

    /// WP22.D7 (ADR-022) / WP-25 (WP25.D1): forwards the guarded metadata-only
    /// commit to the native bridge with destination convergence. The bridge's
    /// guard-last ordering (exact read-back -> paused state -> upload_mode cleared)
    /// makes promotion truthful; a failure leaves the torrent temporary and guarded.
    /// On success, seeds savePathsByTorrentID from the authoritative effective path.
    public func commitMetadataOnly(
        torrentID: String,
        priorities: [UInt8],
        paused: Bool,
        savePath: String?
    ) async throws -> String {
        do {
            let result = try await coordinator.commitMetadataOnly(
                torrentID: torrentID,
                priorities: priorities,
                paused: paused,
                savePath: savePath
            )
            let trimmedRequested = savePath?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let requested = trimmedRequested, !requested.isEmpty {
                guard let effectivePath = result.effectiveSavePath, !effectivePath.isEmpty else {
                    throw EngineCoordinatorError.io
                }
                savePathsByTorrentID[torrentID] = effectivePath
                return effectivePath
            } else {
                // Optional legacy result decoding still supported; never seeded from request.
                if let effectivePath = result.effectiveSavePath, !effectivePath.isEmpty {
                    savePathsByTorrentID[torrentID] = effectivePath
                    return effectivePath
                }
                return ""
            }
        } catch {
            throw Self.mappedBridgeError(error, operation: "commitMetadataOnly")
        }
    }

    public func editTrackers(torrentID: String, trackerTiers: [[String]]) async throws {
        do {
            try await coordinator.editTrackers(torrentID: torrentID, trackerTiers: trackerTiers)
        } catch {
            throw Self.mappedBridgeError(error, operation: "editTrackers")
        }
    }

    /// Reject-only compatibility stub. Accepted live edits are nested.
    public func editTrackers(torrentID: String, trackers: [String]) async throws {
        throw EngineCoordinatorError.unsupportedOperation("scalar tracker edit")
    }

    public func reannounce(torrentID: String) async throws {
        do {
            try await coordinator.reannounce(torrentID: torrentID)
        } catch {
            throw Self.mappedBridgeError(error, operation: "reannounce")
        }
    }

    /// Drains the alert queue, folds the latest per-torrent progress/state
    /// into the cache, and reports one status per known torrent.
    public func statusUpdate() async throws -> [TransferTorrentStatus] {
        try await statusUpdate(maxAlerts: 200)
    }

    public func statusUpdate(maxAlerts: Int) async throws -> [TransferTorrentStatus] {
        let boundedBatch = max(1, min(maxAlerts, resourceBudget.alertDrainBatch))
        let alerts = try await coordinator.drainAlerts(maxCount: boundedBatch)
        if let drainMessage = EngineAlertDTO.alertDrainLogMessage(count: alerts.count) {
            TorrentinoLog.record(category: "transfer", level: "debug", message: drainMessage)
        }
        for alert in alerts {
            guard let torrentID = alert.torrentID, !torrentID.isEmpty else { continue }
            if let savePath = alert.savePath, !savePath.isEmpty {
                savePathsByTorrentID[torrentID] = savePath
            }
            let projectedHealth = Self.health(
                from: alert.error ?? (alert.kind == "error" ? alert.message : nil),
                kind: alert.kind
            )
            statusCache.merge(
                CachedTorrentStatus(
                    fraction: alert.progress,
                    state: alert.state,
                    error: alert.error ?? (alert.kind == "error" ? alert.message : nil),
                    health: projectedHealth,
                    downloadRate: alert.downloadRate,
                    uploadRate: alert.uploadRate,
                    downloadedBytes: alert.downloadedBytes,
                    uploadedBytes: alert.uploadedBytes,
                    peersConnected: alert.peersConnected,
                    seedsTotal: alert.seedsTotal,
                    name: alert.name,
                    totalSize: alert.totalSize
                ),
                for: torrentID
            )
            if alert.kind == "removed" {
                statusCache.remove(torrentID)
                lastProjectedStatuses.removeValue(forKey: torrentID)
                savePathsByTorrentID.removeValue(forKey: torrentID)
                continue
            }
            if projectedHealth != .healthy {
                let alertLog = EngineAlertDTO.alertLogMessage(for: alert)
                TorrentinoLog.record(category: "transfer", level: alertLog.severity, message: alertLog.message)
            }
        }
        // A first-ever failed status poll has no prior sample to merge into.
        // Keep the cache's -1 unknown sentinel internal; the coordinator's
        // value types remain non-negative and receive neutral zeroes until a
        // successful sample arrives. Existing live values were preserved above.
        let projected = statusCache.entries.map { torrentID, snapshot in
            TransferTorrentStatus(
                engineID: torrentID,
                progressFraction: max(0, min(1, snapshot.fraction)),
                downloadedBytes: max(0, snapshot.downloadedBytes),
                uploadedBytes: max(0, snapshot.uploadedBytes),
                downloadBytesPerSec: max(0, snapshot.downloadRate),
                uploadBytesPerSec: max(0, snapshot.uploadRate),
                peersConnected: max(0, snapshot.peersConnected),
                seedsTotal: max(0, snapshot.seedsTotal),
                activity: Self.activity(from: snapshot.state),
                health: snapshot.health,
                etaSeconds: nil,
                metadataName: snapshot.name,
                totalBytes: snapshot.totalSize,
                savePath: savePathsByTorrentID[torrentID]
            )
        }
        for status in projected {
            if let previous = lastProjectedStatuses[status.engineID],
               (previous.activity != status.activity || previous.health != status.health) {
                TorrentinoLog.record(
                    category: "transfer",
                    level: status.health == .healthy ? "notice" : "warning",
                    message: "transfer transition engineID=\(status.engineID) activity=\(previous.activity.rawValue)->\(status.activity.rawValue) health=\(previous.health)->\(status.health)"
                )
            }
            lastProjectedStatuses[status.engineID] = status
        }
        return projected
    }

    public func aggregateHealth() async throws -> TransferAggregateStats {
        let health = try await coordinator.health()
        return TransferAggregateStats(
            downloadBytesPerSec: Int64(health.downloadRate),
            uploadBytesPerSec: Int64(health.uploadRate),
            totalSizeBytes: 0,
            activeCount: health.activeTorrents,
            totalCount: 0
        )
    }

    /// libtorrent torrent_status state → TorrentActivity (v1 subset).
    static func activity(from state: Int) -> TorrentActivity {
        LibtorrentActivityMapper.activity(from: state)
    }

    /// Projects only live/native faults. A warning alert by itself is
    /// transient; the next live status sample carries the healthy clear.
    static func health(from error: String?, kind: String) -> TorrentHealth {
        LibtorrentActivityMapper.health(from: error, kind: kind)
    }

    static func health(from error: String?) -> TorrentHealth {
        health(from: error, kind: "error")
    }

    private static func mappedBridgeError(_ error: Error, operation: String) -> Error {
        if let coordinatorError = error as? EngineCoordinatorError,
           case .unsupportedOperation(let details) = coordinatorError {
            return EngineFault.unsupportedOperation(operation: operation, details: details)
        }
        if let coordinatorError = error as? EngineCoordinatorError,
           case .invalidArgument = coordinatorError {
            return EngineFault.invalidArgument(details: "operation=\(operation)")
        }
        return error
    }

    private static func sessionConfiguration(for settings: EngineSettings) -> SessionConfigurationDTO {
        EngineCoordinator.sessionConfiguration(for: settings)
    }

    private static func defaultSessionConfiguration(for budget: EngineResourceBudget) -> SessionConfigurationDTO {
        SessionConfigurationDTO(
            listenPort: 0,
            downloadDir: nil,
            enableDHT: false,
            enableLSD: false,
            enableUPnP: false,
            enableNATPMP: false,
            encryptionEnabled: true,
            maxConnections: max(1, budget.maxPeerConnections),
            maxActiveDownloads: max(1, budget.maxActiveDownloads),
            maxActiveSeeds: max(1, budget.maxActiveSeeds),
            maxConnectionAttempts: max(0, budget.maxConnectionAttempts),
            cacheBytes: max(1, budget.cacheBytes),
            alertQueueSize: UInt32(clamping: max(1, budget.alertDrainBatch * 4))
        )
    }
}

extension BridgeTransferEngine: CreatorIndependentVerifier {
    func verifyCreatorTorrent(data: Data) async throws -> IndependentMetainfoIdentity {
        // Use the same bridge adapter the agent already owns.
        let dto = try await coordinator.verifyTorrent(data: data)
        let v1 = dto.hasV1 ? Self.creatorDataFromHex(dto.v1Hash) : nil
        let v2 = dto.hasV2 ? Self.creatorDataFromHex(dto.v2Hash) : nil
        guard (!dto.hasV1 || v1?.count == 20), (!dto.hasV2 || v2?.count == 32) else {
            throw EngineFault.corruptData(details: "pinned libtorrent returned malformed info identity")
        }
        return IndependentMetainfoIdentity(v1: v1, v2: v2)
    }

    private static func creatorDataFromHex(_ value: String) -> Data? {
        let normalized = value.lowercased()
        guard normalized.count % 2 == 0, normalized.allSatisfy({ $0.isHexDigit }) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(normalized.count / 2)
        var index = normalized.startIndex
        while index < normalized.endIndex {
            let next = normalized.index(index, offsetBy: 2)
            guard let byte = UInt8(normalized[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }
}
