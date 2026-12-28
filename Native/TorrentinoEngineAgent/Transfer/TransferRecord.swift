// Layer: EngineAgent (Transfer).
// Role: the agent's authoritative in-memory torrent record and the engine
// abstraction the TransferCoordinator talks to. The coordinator is the only
// writer; records are immutable once built so snapshots can be derived safely.
// Must-not: perform I/O, mutate itself, or hold engine handles.
// Invariants: Sendable value types; engineID is the bridge's torrent id
// (v1 info-hash hex); revision is the per-record monotonic counter.

import Foundation
import TorrentinoIPC

/// Per-file desired selection (v1: skip | normal). Kept on the record so
/// fetchFiles can report it and a re-add can re-apply it.
public struct RecordFileSelection: Codable, Sendable, Equatable, Hashable {
    public let relativePath: String
    public let priority: FileSelectionPriority

    public init(relativePath: String, priority: FileSelectionPriority) {
        self.relativePath = relativePath
        self.priority = priority
    }
}

/// One authoritative torrent record inside the agent.
public struct TransferRecord: Sendable, Equatable, Identifiable {
    public let id: TorrentRecordID
    public let contentIdentity: ContentIdentity
    public let displayName: String
    public let desiredState: DesiredTorrentState
    public let activity: TorrentActivity
    public let health: TorrentHealth
    public let totalBytes: Int64
    public let downloadedBytes: Int64
    public let uploadedBytes: Int64
    public let downloadBytesPerSec: Int64
    public let uploadBytesPerSec: Int64
    public let peersConnected: Int
    public let seedsTotal: Int
    public let engineID: String?
    public let metainfoData: Data?
    public let trackers: [String]
    /// The durable metainfo/topology projection used for fetch and edit. The
    /// flat `trackers` field remains an engine compatibility projection only.
    public let trackerTiers: [[String]]
    public let limits: TorrentinoIPC.TransferLimits
    public let fileSelection: [RecordFileSelection]
    public let saveLocation: PersistedLocation
    public let addedAt: Int64
    public let revision: UInt64

    public init(
        id: TorrentRecordID,
        contentIdentity: ContentIdentity,
        displayName: String,
        desiredState: DesiredTorrentState,
        activity: TorrentActivity,
        health: TorrentHealth,
        totalBytes: Int64,
        downloadedBytes: Int64,
        uploadedBytes: Int64,
        downloadBytesPerSec: Int64,
        uploadBytesPerSec: Int64,
        peersConnected: Int,
        seedsTotal: Int,
        engineID: String?,
        metainfoData: Data?,
        trackerTiers: [[String]],
        fileSelection: [RecordFileSelection],
        saveLocation: PersistedLocation,
        addedAt: Int64,
        revision: UInt64,
        limits: TorrentinoIPC.TransferLimits = TorrentinoIPC.TransferLimits()
    ) {
        self.id = id
        self.contentIdentity = contentIdentity
        self.displayName = displayName
        self.desiredState = desiredState
        self.activity = activity
        self.health = health
        self.totalBytes = totalBytes
        self.downloadedBytes = downloadedBytes
        self.uploadedBytes = uploadedBytes
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
        self.peersConnected = peersConnected
        self.seedsTotal = seedsTotal
        self.engineID = engineID
        self.metainfoData = metainfoData
        self.trackerTiers = trackerTiers
        self.trackers = trackerTiers.flatMap { $0 }
        self.limits = limits
        self.fileSelection = fileSelection
        self.saveLocation = saveLocation
        self.addedAt = addedAt
        self.revision = revision
    }

    public var progressFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(downloadedBytes) / Double(totalBytes)))
    }

    public var isCompleted: Bool {
        totalBytes > 0 && downloadedBytes >= totalBytes && (activity == .seeding || activity == .idle)
    }

    public func snapshot(revision: UInt64) -> TorrentSnapshot {
        TorrentSnapshot(
            id: id,
            contentIdentity: contentIdentity,
            displayName: displayName,
            desiredState: desiredState,
            activity: activity,
            health: health,
            progress: TransferProgress(
                fraction: progressFraction,
                totalBytes: totalBytes,
                downloadedBytes: downloadedBytes,
                uploadedBytes: uploadedBytes
            ),
            rates: TransferRates(
                downloadBytesPerSec: downloadBytesPerSec,
                uploadBytesPerSec: uploadBytesPerSec
            ),
            peers: PeerSummary(connected: peersConnected, halfOpen: 0, total: peersConnected + seedsTotal),
            limits: limits,
            saveLocation: saveLocation,
            revision: revision
        )
    }
}

/// Engine-wide aggregate counters for the status bar.
public struct TransferAggregateStats: Sendable, Equatable {
    public let downloadBytesPerSec: Int64
    public let uploadBytesPerSec: Int64
    public let totalSizeBytes: Int64
    public let activeCount: Int
    public let totalCount: Int

    public init(downloadBytesPerSec: Int64, uploadBytesPerSec: Int64, totalSizeBytes: Int64, activeCount: Int, totalCount: Int) {
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
        self.totalSizeBytes = totalSizeBytes
        self.activeCount = activeCount
        self.totalCount = totalCount
    }

    public static let zero = TransferAggregateStats(
        downloadBytesPerSec: 0, uploadBytesPerSec: 0, totalSizeBytes: 0, activeCount: 0, totalCount: 0
    )
}

/// Per-torrent live engine status, as reported by the engine's status pump.
public struct TransferTorrentStatus: Sendable, Equatable {
    /// Bridge torrent id: v1 info-hash hex (matches record.engineID).
    public let engineID: String
    public let progressFraction: Double
    public let downloadedBytes: Int64
    public let uploadedBytes: Int64
    public let downloadBytesPerSec: Int64
    public let uploadBytesPerSec: Int64
    public let peersConnected: Int
    public let seedsTotal: Int
    /// Engine metadata projection; nil/-1 mean the magnet has not resolved
    /// its torrent info yet.
    public let metadataName: String?
    public let totalBytes: Int64
    public let activity: TorrentActivity
    public let health: TorrentHealth
    public let etaSeconds: Int64?
    public let savePath: String?
    public init(
        engineID: String,
        progressFraction: Double,
        downloadedBytes: Int64,
        uploadedBytes: Int64,
        downloadBytesPerSec: Int64,
        uploadBytesPerSec: Int64,
        peersConnected: Int,
        seedsTotal: Int,
        activity: TorrentActivity,
        health: TorrentHealth,
        etaSeconds: Int64?,
        metadataName: String? = nil,
        totalBytes: Int64 = -1,
        savePath: String? = nil
    ) {
        self.engineID = engineID
        self.progressFraction = progressFraction
        self.downloadedBytes = downloadedBytes
        self.uploadedBytes = uploadedBytes
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
        self.peersConnected = peersConnected
        self.seedsTotal = seedsTotal
        self.metadataName = metadataName
        self.totalBytes = totalBytes
        self.activity = activity
        self.health = health
        self.etaSeconds = etaSeconds
        self.savePath = savePath
    }
}

/// The engine surface the TransferCoordinator needs. Production is backed by
/// the WP-04 libtorrent bridge; tests use an in-memory stub.
public protocol TransferEngine: Sendable {
    var isStarted: Bool { get async }
    func start(configuration: EngineSettings?) async throws
    func start(configuration: EngineSettings?, sessionState: Data?) async throws
    func saveSessionState() async throws -> Data
    func torrentTrackers(torrentID: String) async throws -> [TrackerEntry]
    func torrentPeers(torrentID: String) async throws -> [PeerEntry]
    func fileProgress(torrentID: String) async throws -> [Int64]
    /// Applies the effective system budget to native session policy. The
    /// default keeps lightweight test engines source-compatible; production
    /// bridges override it.
    func apply(resourceBudget: EngineResourceBudget) async throws
    /// Restarts the native engine and returns only after its session is live.
    func restart(configuration: EngineSettings?) async throws
    func apply(settings: EngineSettings) async throws
    func add(specification: AddSpecificationDTO) async throws -> AddResultDTO
    func pause(torrentID: String) async throws
    func resume(torrentID: String) async throws
    func recheck(torrentID: String) async throws
    func remove(torrentID: String) async throws
    /// WP-10: async storage move for the torrent's payload to
    /// `destinationPath` (destination files are adopted, never overwritten).
    func moveStorage(torrentID: String, destinationPath: String) async throws
    func setLimits(torrentID: String, limits: TorrentinoIPC.TransferLimits) async throws
    /// WP22.D5 (ADR-022): applies the complete selected/skipped priority
    /// vector in metainfo file order (.normal -> 4, .skip -> 0). Production
    /// bridges perform a bounded native read-back before reporting success.
    func setFileSelection(torrentID: String, priorities: [UInt8]) async throws
    /// WP22.D7 (ADR-022) / WP-25 (WP25.D1): guarded promotion of a temporary metadata-only
    /// torrent: converges destination storage if specified, applies the full
    /// priority vector behind the native upload_mode guard, applies the paused
    /// state, then releases the guard last. Returns verified effective save path.
    func commitMetadataOnly(torrentID: String, priorities: [UInt8], paused: Bool, savePath: String?) async throws -> String
    /// Accepted live edits are complete nested replacements. The scalar
    /// overload below remains only as a reject-only compatibility surface.
    func editTrackers(torrentID: String, trackerTiers: [[String]]) async throws
    func editTrackers(torrentID: String, trackers: [String]) async throws
    func reannounce(torrentID: String) async throws
    /// Requests the engine's exact bencoded resume buffer, including the
    /// resolved info dictionary for magnet-added torrents.
    func requestResumeData(torrentID: String) async throws -> Data
    /// Drains the alert queue, folds the latest per-torrent progress/state
    /// into the cache, and reports one status per known torrent.
    func statusUpdate() async throws -> [TransferTorrentStatus]
    /// Bounded alert drain variant. The default keeps test engines and older
    /// adapters source-compatible while production bridges honor the budget.
    func statusUpdate(maxAlerts: Int) async throws -> [TransferTorrentStatus]
    /// Engine-wide aggregate health (used when per-torrent rates are
    /// unavailable from the underlying engine).
    func aggregateHealth() async throws -> TransferAggregateStats
}

public extension TransferEngine {
    func start(configuration: EngineSettings?, sessionState: Data?) async throws {
        try await start(configuration: configuration)
    }

    func saveSessionState() async throws -> Data {
        throw EngineCoordinatorError.unsupportedOperation("session state")
    }

    func torrentTrackers(torrentID: String) async throws -> [TrackerEntry] {
        []
    }

    func torrentPeers(torrentID: String) async throws -> [PeerEntry] {
        []
    }

    func fileProgress(torrentID: String) async throws -> [Int64] {
        []
    }

    func requestResumeData(torrentID: String) async throws -> Data {
        throw EngineCoordinatorError.unsupportedOperation("resume data")
    }
}

public extension TransferEngine {
    func apply(resourceBudget: EngineResourceBudget) async throws {}

    func restart(configuration: EngineSettings?) async throws {
        throw EngineCoordinatorError.unsupportedOperation("safe engine restart")
    }

    func statusUpdate(maxAlerts: Int) async throws -> [TransferTorrentStatus] {
        try await statusUpdate()
    }

    func setFileSelection(torrentID: String, priorities: [UInt8]) async throws {
        throw EngineCoordinatorError.unsupportedOperation("file selection")
    }

    func commitMetadataOnly(torrentID: String, priorities: [UInt8], paused: Bool, savePath: String?) async throws -> String {
        throw EngineCoordinatorError.unsupportedOperation("metadata-only commit")
    }

    func moveStorage(torrentID: String, destinationPath: String) async throws {
        throw EngineCoordinatorError.unsupportedOperation("storage move")
    }

    func editTrackers(torrentID: String, trackerTiers: [[String]]) async throws {
        throw EngineCoordinatorError.unsupportedOperation("structured tracker edit")
    }

    func editTrackers(torrentID: String, trackers: [String]) async throws {
        throw EngineCoordinatorError.unsupportedOperation("scalar tracker edit")
    }
}

/// Optional, synchronous liveness sink used by the agent's light health lane.
/// It carries counters only; it never owns engine or persistence state.
public protocol EngineHealthReporter: Sendable {
    func noteEngineTick()
    func noteEngineFailure()
    func updateSystemConditions(_ conditions: SystemConditions)
    func updateEventQueueDepth(_ depth: Int)
}
