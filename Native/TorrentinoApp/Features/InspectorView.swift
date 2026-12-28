// Layer: UI (WP-08 Inspector window / sheet).
// Role: native macOS Inspector (⌘I) with General, Activity, Files, and Settings tabs,
// synchronized with table selection.
// Must-not: mutate engine state directly (routes through TorrentListViewModel command lane).
// Invariants: Accessibility-compliant (VoiceOver labels/hints, high contrast, reduce motion).

import SwiftUI
import TorrentinoIPC

struct InspectorView: View {
    let torrent: TorrentSnapshot?
    @ObservedObject var viewModel: TorrentListViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var selectedTab: InspectorTab = .general
    @State private var activitySubTab: ActivitySubTab = .trackers
    @State private var trackers: [TrackerEntry] = []
    @State private var peers: [PeerEntry] = []
    @State private var newTrackerURL = ""

    enum ActivitySubTab: Hashable {
        case trackers
        case peers
    }

    enum InspectorTab: Hashable, CaseIterable {
        case general
        case activity
        case files
        case settings

        var title: String {
            switch self {
            case .general: return String(localized: "inspector.tab.general")
            case .activity: return String(localized: "inspector.tab.activity")
            case .files: return String(localized: "inspector.tab.files")
            case .settings: return String(localized: "inspector.tab.settings")
            }
        }

        var icon: String {
            switch self {
            case .general: return "info.circle"
            case .activity: return "chart.bar"
            case .files: return "doc.on.doc"
            case .settings: return "slider.horizontal.3"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $selectedTab) {
                generalTab
                    .tabItem { Label(InspectorTab.general.title, systemImage: InspectorTab.general.icon) }
                    .tag(InspectorTab.general)

                activityTab
                    .tabItem { Label(InspectorTab.activity.title, systemImage: InspectorTab.activity.icon) }
                    .tag(InspectorTab.activity)

                filesTab
                    .tabItem { Label(InspectorTab.files.title, systemImage: InspectorTab.files.icon) }
                    .tag(InspectorTab.files)

                settingsTab
                    .tabItem { Label(InspectorTab.settings.title, systemImage: InspectorTab.settings.icon) }
                    .tag(InspectorTab.settings)
            }
            .padding(16)
        }
        .frame(width: 540, height: 460)
        .task(id: torrent?.id) {
            await loadTrackers()
            await loadPeers()
            loadLimitFields()
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedTab)
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    contrast == .increased ? Color.primary : Color.secondary.opacity(0.25),
                    lineWidth: contrast == .increased ? 2 : 1
                )
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: AppLogo.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(torrent?.displayName ?? String(localized: "inspector.no_selection"))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let torrent {
                    Text("\(byteCount(torrent.progress.totalBytes)) · \(stateText(torrent))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(String(localized: "common.close")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            if let torrent {
                if let healthDescription = healthDescription(for: torrent.health) {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(healthDescription)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }
                }
                LabeledContent(String(localized: "inspector.general.name"), value: torrent.displayName)
                LabeledContent(String(localized: "inspector.general.size"), value: byteCount(torrent.progress.totalBytes))
                LabeledContent(String(localized: "inspector.general.downloaded"), value: byteCount(torrent.progress.downloadedBytes))
                LabeledContent(String(localized: "inspector.general.uploaded"), value: byteCount(torrent.progress.uploadedBytes))
                LabeledContent(String(localized: "inspector.general.save_path"), value: torrent.saveLocation.path)
                LabeledContent(String(localized: "inspector.general.info_hash"), value: torrent.contentIdentity?.infoHashV1?.map { String(format: "%02x", $0) }.joined() ?? String(localized: "common.unknown"))
            } else {
                Text(String(localized: "inspector.no_selection"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Presentation-only mapping. The agent's health value remains untouched;
    /// the inspector chooses localized copy without applying recovery rules.
    private func healthDescription(for health: TorrentHealth) -> String? {
        switch health {
        case .healthy:
            return nil
        case .waitingForNetwork:
            return String(localized: "error.network_unavailable")
        case .waitingForVolume:
            return String(localized: "error.volume_unavailable")
        case .waitingForSpace:
            return String(localized: "error.insufficient_space")
        case .permissionDenied:
            return String(localized: "error.permission_denied")
        case .recoverableError(let code), .fatalError(let code):
            switch code {
            case .resourceConstrained:
                return String(localized: "error.resource_constrained")
            case .systemSleeping:
                return String(localized: "error.system_sleeping")
            case .storeError:
                return String(localized: "error.store_error")
            case .crashLoopSafeMode:
                return String(localized: "engine.degraded.safe_recovery")
            default:
                return String(localized: "error.internal")
            }
        }
    }

    private var activityTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let torrent {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "inspector.activity.down_rate"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(byteRate(torrent.rates.downloadBytesPerSec))
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "inspector.activity.up_rate"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(byteRate(torrent.rates.uploadBytesPerSec))
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "inspector.activity.peers"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text("\(torrent.peers.connected)")
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "inspector.activity.ratio"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(ratioText(for: torrent))
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                    }
                }

                Divider()

                HStack {
                    Picker("", selection: $activitySubTab) {
                        Text("\(String(localized: "inspector.activity.trackers")) (\(trackers.count))")
                            .tag(ActivitySubTab.trackers)
                        Text("\(String(localized: "inspector.activity.peers")) (\(peers.count))")
                            .tag(ActivitySubTab.peers)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)

                    Spacer()

                    if activitySubTab == .trackers {
                        Button(String(localized: "inspector.activity.reannounce")) {
                            Task {
                                await viewModel.reannounce(torrent.id)
                                await loadTrackers()
                            }
                        }
                        .accessibilityLabel(String(localized: "inspector.activity.reannounce.hint"))
                    } else {
                        Button(String(localized: "inspector.activity.refresh_peers")) {
                            Task { await loadPeers() }
                        }
                    }
                }

                if let commandError = viewModel.commandError {
                    Label(commandError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                        .textSelection(.enabled)
                }

                if activitySubTab == .trackers {
                    List {
                        ForEach(Array(trackers.enumerated()), id: \.offset) { _, tracker in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(trackerStatusColor(tracker.status))
                                    .frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tracker.url)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    if let msg = tracker.message, !msg.isEmpty {
                                        Text(msg)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if tracker.seeds > 0 || tracker.peers > 0 {
                                    Text("S:\(tracker.seeds) P:\(tracker.peers)")
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                Text(trackerStatusText(tracker.status))
                                    .font(.caption)
                                    .foregroundStyle(trackerStatusColor(tracker.status))
                                Button {
                                    removeTracker(tierIndex: tracker.tierIndex, urlIndex: tracker.urlIndex)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(String(localized: "inspector.activity.remove_tracker"))
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(String(localized: "inspector.activity.tracker_url"), text: $newTrackerURL)
                            .textFieldStyle(.roundedBorder)
                        Button(String(localized: "inspector.activity.add_tracker")) {
                            addTracker()
                        }
                        .disabled(newTrackerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } else {
                    if peers.isEmpty {
                        Text(String(localized: "inspector.peers.empty"))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(peers, id: \.peerID) { peer in
                            HStack(spacing: 8) {
                                Image(systemName: peer.isSeed ? "arrow.up.circle.fill" : "person.fill")
                                    .foregroundStyle(peer.isSeed ? .green : .secondary)
                                    .font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(peer.ipAddress):\(peer.port)")
                                        .font(.callout)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                    if let client = peer.clientName, !client.isEmpty {
                                        Text(client)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text("\(Int(peer.progress * 100))%")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 38, alignment: .trailing)
                                if peer.downloadBytesPerSec > 0 {
                                    Text("↓ \(byteRate(peer.downloadBytesPerSec))")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.blue)
                                }
                                if peer.uploadBytesPerSec > 0 {
                                    Text("↑ \(byteRate(peer.uploadBytesPerSec))")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    }
                }
            } else {
                Text(String(localized: "inspector.no_selection"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var filesTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.files.isEmpty {
                Text(String(localized: "torrents.files.empty"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.files, id: \.relativePath) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.kind == .directory ? "folder.fill" : "doc.fill")
                            .foregroundStyle(.secondary)
                        Text(entry.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if let fraction = entry.progressFraction {
                            Text("\(Int(fraction * 100))%")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(fraction >= 1.0 ? .green : .secondary)
                        }
                        Text(byteCount(entry.sizeBytes))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if entry.kind == .file {
                            viewModel.openSelectedFile(entry)
                        }
                    }
                }
            }
        }
    }

    @State private var maxDownKB: String = ""
    @State private var maxUpKB: String = ""
    @State private var sequentialDownload: Bool = false

    private var settingsTab: some View {
        Form {
            if let torrent {
                Section(String(localized: "inspector.settings.bandwidth")) {
                    TextField(String(localized: "inspector.settings.max_down"), text: $maxDownKB)
                        .textFieldStyle(.roundedBorder)
                    TextField(String(localized: "inspector.settings.max_up"), text: $maxUpKB)
                        .textFieldStyle(.roundedBorder)
                    Text(String(localized: "inspector.settings.unlimited"))
                        .font(.caption)
                        .foregroundStyle(contrast == .increased ? .primary : .secondary)
                }

                Section(String(localized: "inspector.settings.download_mode")) {
                    Toggle(String(localized: "inspector.settings.sequential_download"), isOn: $sequentialDownload)
                    Text(String(localized: "inspector.settings.sequential_download.help"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button(String(localized: "inspector.settings.apply")) {
                        switch parsedLimits() {
                        case .success(let limits):
                            Task { await viewModel.setLimits(torrent.id, limits: limits) }
                        case .failure(let error):
                            viewModel.surfaceCommandError(
                                EngineFault.invalidArgument(details: error.description, recordID: torrent.id),
                                fallback: "limits.failed"
                            )
                        }
                    }
                    if let commandError = viewModel.commandError {
                        Label(commandError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
            } else {
                Text(String(localized: "inspector.no_selection"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private enum LimitInputError: Error, CustomStringConvertible {
        case invalid(field: String)
        case overflow(field: String)

        var description: String {
            switch self {
            case .invalid(let field): return "\(field) is not a valid limit"
            case .overflow(let field): return "\(field) is outside the supported range"
            }
        }
    }

    private func parsedLimits() -> Result<TransferLimits, LimitInputError> {
        do {
            let down = try parseBandwidth(maxDownKB, field: "maxDownloadBytesPerSec")
            let up = try parseBandwidth(maxUpKB, field: "maxUploadBytesPerSec")
            return .success(TransferLimits(
                maxDownloadBytesPerSec: down,
                maxUploadBytesPerSec: up,
                ratioLimit: nil,
                seedTimeSeconds: nil,
                sequentialDownload: sequentialDownload
            ))
        } catch let error as LimitInputError {
            return .failure(error)
        } catch {
            return .failure(.invalid(field: "limits"))
        }
    }

    private func parseBandwidth(_ raw: String, field: String) throws -> Int64 {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return 0 }
        guard let kilobytes = Int64(value), kilobytes >= 0 else {
            throw LimitInputError.invalid(field: field)
        }
        let (bytes, overflow) = kilobytes.multipliedReportingOverflow(by: 1024)
        guard !overflow, bytes <= TransferLimits.maxBandwidthBytesPerSec else {
            throw LimitInputError.overflow(field: field)
        }
        return bytes
    }

    private func loadLimitFields() {
        guard let torrent else { return }
        maxDownKB = torrent.limits.maxDownloadBytesPerSec.map { $0 > 0 ? String($0 / 1024) : "" } ?? ""
        maxUpKB = torrent.limits.maxUploadBytesPerSec.map { $0 > 0 ? String($0 / 1024) : "" } ?? ""
        sequentialDownload = torrent.limits.sequentialDownload ?? false
    }

    private func loadPeers() async {
        guard let torrent else {
            peers = []
            return
        }
        peers = await viewModel.fetchPeers(for: torrent)
    }

    private func ratioText(for torrent: TorrentSnapshot) -> String {
        let denom = max(torrent.progress.downloadedBytes, torrent.progress.totalBytes)
        guard denom > 0 else { return "0.00" }
        let ratio = Double(torrent.progress.uploadedBytes) / Double(denom)
        return String(format: "%.2f", ratio)
    }

    private func trackerStatusText(_ status: TrackerStatus) -> String {
        switch status {
        case .working: return String(localized: "inspector.tracker.active")
        case .updating: return String(localized: "inspector.tracker.updating")
        case .notWorking: return String(localized: "inspector.tracker.error")
        case .disabled: return String(localized: "inspector.tracker.disabled")
        }
    }

    private func trackerStatusColor(_ status: TrackerStatus) -> Color {
        switch status {
        case .working: return .green
        case .updating: return .orange
        case .notWorking: return .red
        case .disabled: return .secondary
        }
    }

    private func loadTrackers() async {
        guard let torrent else { return }
        do {
            var cursor: PageCursor?
            var loaded: [TrackerEntry] = []
            while true {
                let command = EngineCommandV1.fetchTrackers(FetchTrackersRequest(
                    requestID: RequestID(),
                    recordID: torrent.id,
                    cursor: cursor,
                    pageSize: 100,
                    expectedRevision: torrent.revision
                ))
                guard case .trackers(let page) = try await viewModel.client.sendCommand(command) else {
                    throw EngineClientError.protocolMismatch(details: "unexpected fetchTrackers reply")
                }
                loaded.append(contentsOf: page.items)
                guard let nextCursor = page.nextCursor else { break }
                cursor = nextCursor
            }
            trackers = loaded
        } catch {
            viewModel.surfaceCommandError(error, fallback: "trackers.failed")
        }
    }

    private func addTracker() {
        guard let torrent else { return }
        let value = newTrackerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        newTrackerURL = ""
        Task {
            var tiers = trackerTiersFromRows()
            if tiers.isEmpty {
                tiers = [[value]]
            } else {
                tiers[tiers.index(before: tiers.endIndex)].append(value)
            }
            await viewModel.editTrackers(torrent.id, trackerTiers: tiers)
            await loadTrackers()
        }
    }

    private func removeTracker(tierIndex: Int, urlIndex: Int) {
        guard let torrent else { return }
        Task {
            var tiers = trackerTiersFromRows()
            guard tiers.indices.contains(tierIndex), tiers[tierIndex].indices.contains(urlIndex) else { return }
            tiers[tierIndex].remove(at: urlIndex)
            if tiers[tierIndex].isEmpty {
                tiers.remove(at: tierIndex)
            }
            await viewModel.editTrackers(torrent.id, trackerTiers: tiers)
            await loadTrackers()
        }
    }

    /// Rebuilds a complete replacement from explicit row positions. URL text
    /// is never used as identity, so repeated URLs remain separate entries.
    private func trackerTiersFromRows() -> [[String]] {
        guard let maxTier = trackers.map(\TrackerEntry.tierIndex).max() else { return [] }
        var positioned = Array(repeating: [String?](), count: maxTier + 1)
        for tracker in trackers where tracker.tierIndex >= 0 {
            guard tracker.tierIndex < positioned.count else { continue }
            guard tracker.urlIndex >= 0 else { continue }
            while positioned[tracker.tierIndex].count <= tracker.urlIndex {
                positioned[tracker.tierIndex].append(nil)
            }
            positioned[tracker.tierIndex][tracker.urlIndex] = tracker.url
        }
        guard positioned.allSatisfy({ !$0.contains(where: { $0 == nil }) }) else { return [] }
        return positioned.map { $0.compactMap { $0 } }
    }

    private func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func byteRate(_ bytesPerSec: Int64) -> String {
        "\(byteCount(bytesPerSec))/s"
    }

    private func stateText(_ torrent: TorrentSnapshot) -> String {
        if torrent.desiredState == .paused {
            return String(localized: "torrents.status.paused")
        }
        switch torrent.activity {
        case .downloading: return String(localized: "torrents.status.downloading")
        case .seeding: return String(localized: "torrents.status.seeding")
        case .checking: return String(localized: "torrents.status.checking")
        case .fetchingMetadata: return String(localized: "torrents.status.fetching_metadata")
        case .queued: return String(localized: "torrents.status.queued")
        case .pendingAdd, .moving, .removing, .idle: return String(localized: "torrents.status.idle")
        }
    }
}
