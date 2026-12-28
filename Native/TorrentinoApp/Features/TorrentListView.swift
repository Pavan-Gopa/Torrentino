// Layer: UI (WP-08 transfer window).
// Role: native SwiftUI table of authoritative torrents with column sorting, search filtering,
// multi-selection batch operations, drag-and-drop, context menus, and Inspector pane sync.
// Must-not: show invented data as authoritative, block main actor, or bypass command lane.
// Invariants: every cell renders snapshot fields; accessibility & localization fully supported.

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TorrentinoIPC

struct TorrentListView: View {
    @ObservedObject var viewModel: TorrentListViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var selectedFilter: TorrentListFilter? = .all
    @State private var sortOrder = [KeyPathComparator(\TorrentSnapshot.displayName)]
    @AppStorage(FilesPaneSizing.persistenceKey) private var persistedFilesPaneHeight = 0.0
    @AppStorage(TorrentinoWindowPreferences.filesPaneVisibleKey) private var showFilesPane = true
    @AppStorage(TorrentinoWindowPreferences.compactModeKey) private var compactMode = false
    @AppStorage(TorrentinoWindowPreferences.compactFloatOnTopKey) private var compactFloatOnTop = false
    @State private var removalConfirmation = TorrentRemovalConfirmationRouter()
    @State private var compactExpandedTorrentID: TorrentRecordID?

    var body: some View {
        Group {
            if compactMode {
                compactBody
            } else {
                fullBody
            }
        }
        .navigationTitle("Torrentino")
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                removalRecoveryBanner
                statusBar
            }
        }
        .sheet(isPresented: $viewModel.showInspector) {
            InspectorView(torrent: viewModel.selectedTorrent, viewModel: viewModel)
        }
        .confirmationDialog(
            String(localized: "remove.confirm.title"),
            isPresented: deleteFilesConfirmationPresented,
            titleVisibility: .visible,
            presenting: removalConfirmation.confirmationSnapshot
        ) { request in
            Button(String(localized: "remove.confirm.delete"), role: .destructive) {
                confirmDeleteFilesRemoval(request)
            }
            Button(String(localized: "common.cancel"), role: .cancel) {
                cancelDeleteFilesRemoval()
            }
        } message: { _ in
            Text(String(localized: "remove.confirm.message"))
        }
        .onChange(of: viewModel.selection) { _ in
            viewModel.selectionDidChange()
        }
        .onChange(of: viewModel.searchFocusRequest) { _ in
            SearchFieldFocusBridge.focusFirstResponder()
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: viewModel.torrents)
    }

    private var fullBody: some View {
        NavigationSplitView {
            filterSidebar
                .navigationSplitViewColumnWidth(min: 145, ideal: 180, max: 240)
        } detail: {
            GeometryReader { geometry in
                ZStack {
                    if showFilesPane {
                        filesSplitView(availableHeight: geometry.size.height)
                    } else {
                        transferTable
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .contentShape(Rectangle())
                .onDrop(of: [.fileURL, .url, .item, .data, .plainText], isTargeted: nil) { providers in
                    handleDrop(providers)
                }
            }
            .searchable(text: $viewModel.searchText, prompt: String(localized: "torrents.search.prompt"))
            .background(SearchFieldFocusBridge(request: viewModel.searchFocusRequest))
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        viewModel.showAddSheet = true
                    } label: {
                        Label(String(localized: "torrents.add"), systemImage: "plus")
                    }
                    .help(String(localized: "torrents.add.help"))
                    .accessibilityLabel(String(localized: "torrents.add"))

                    Button {
                        viewModel.showCreateSheet = true
                    } label: {
                        Label(String(localized: "torrents.create"), systemImage: "doc.badge.plus")
                    }
                    .help(String(localized: "torrents.create.help"))
                    .accessibilityLabel(String(localized: "torrents.create"))

                    if viewModel.canPauseSelected {
                        Button {
                            viewModel.pauseSelected()
                        } label: {
                            Label(String(localized: "torrents.action.pause"), systemImage: "pause.fill")
                        }
                        .help(String(localized: "torrents.action.pause"))
                    } else {
                        Button {
                            viewModel.resumeSelected()
                        } label: {
                            Label(String(localized: "torrents.action.resume"), systemImage: "play.fill")
                        }
                        .disabled(!viewModel.canResumeSelected)
                        .help(String(localized: "torrents.action.resume"))
                    }

                    Button {
                        viewModel.revealSelected()
                    } label: {
                        Label(String(localized: "menu.torrent.reveal"), systemImage: "folder")
                    }
                    .disabled(viewModel.selectedTorrent == nil)
                    .help(String(localized: "menu.torrent.reveal"))

                    Button {
                        viewModel.toggleInspector()
                    } label: {
                        Label(String(localized: "menu.torrent.inspector"), systemImage: "info.circle")
                    }
                    .disabled(viewModel.selectedTorrent == nil)
                    .help(String(localized: "menu.torrent.inspector"))
                    .accessibilityLabel(String(localized: "menu.torrent.inspector"))

                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            showFilesPane.toggle()
                        }
                    } label: {
                        Label(
                            String(localized: "menu.view.files_pane"),
                            systemImage: showFilesPane ? "rectangle.bottomhalf.inset.filled" : "rectangle.bottomhalf.filled"
                        )
                    }
                    .help(String(localized: "menu.view.files_pane"))

                    Button {
                        compactMode = true
                    } label: {
                        Label(String(localized: "compact.enter"), systemImage: "rectangle.compress.vertical")
                    }
                    .help(String(localized: "compact.enter"))
                }
            }
        }
    }

    // MARK: - Compact Mode

    private var compactBody: some View {
        VStack(spacing: 0) {
            compactHeader
            Divider()
            if filteredTorrents.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredTorrents) { torrent in
                            CompactTorrentCard(
                                torrent: torrent,
                                isSelected: viewModel.selection.contains(torrent.id),
                                isFilesExpanded: compactExpandedTorrentID == torrent.id,
                                files: compactExpandedTorrentID == torrent.id ? viewModel.files : [],
                                filesLoading: compactExpandedTorrentID == torrent.id && viewModel.filesLoading,
                                directoryStack: compactExpandedTorrentID == torrent.id ? viewModel.directoryStack : [],
                                onSelect: {
                                    viewModel.select(torrent.id)
                                    if compactExpandedTorrentID == torrent.id {
                                        compactExpandedTorrentID = nil
                                    } else {
                                        compactExpandedTorrentID = torrent.id
                                    }
                                },
                                onDoubleClick: {
                                    viewModel.revealTorrentFolder(torrent)
                                },
                                onPauseResume: {
                                    if torrent.desiredState == .paused {
                                        viewModel.resumeIDs([torrent.id])
                                    } else {
                                        viewModel.pauseIDs([torrent.id])
                                    }
                                },
                                onReveal: {
                                    viewModel.revealTorrentFolder(torrent)
                                },
                                onToggleSequential: {
                                    Task { await viewModel.toggleSequentialDownload(torrent) }
                                },
                                onRecheck: {
                                    Task { await viewModel.requestRecheck(torrent.id) }
                                },
                                onMoveStorage: {
                                    pickDestinationAndMove(for: torrent.id)
                                },
                                onInspector: {
                                    viewModel.select(torrent.id)
                                    viewModel.toggleInspector()
                                },
                                onRemove: {
                                    viewModel.removeIDs([torrent.id], deleteFiles: false)
                                },
                                onRemoveAndDelete: {
                                    requestDeleteFilesConfirmation(for: [torrent.id])
                                },
                                onEnterDirectory: { viewModel.enterDirectory($0) },
                                onUpDirectory: { viewModel.goUpDirectory() },
                                onToggleFile: { path, priority in
                                    Task { await viewModel.setSelection(path, priority: priority) }
                                },
                                onOpenFile: { viewModel.openSelectedFile($0) },
                                onRevealFile: { viewModel.revealFileInFinder($0) },
                                onSelectAllFiles: { Task { await viewModel.selectAllFiles() } },
                                onDeselectAllFiles: { Task { await viewModel.deselectAllFiles() } }
                            )
                        }
                    }
                    .padding(10)
                }
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .item, .data, .plainText], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .background(SearchFieldFocusBridge(request: viewModel.searchFocusRequest))
    }

    private var compactHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "torrents.search.prompt"), text: $viewModel.searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !viewModel.searchText.isEmpty {
                        Button {
                            viewModel.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))

                Button {
                    viewModel.showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "torrents.add.help"))

                Button {
                    compactFloatOnTop.toggle()
                } label: {
                    Image(systemName: compactFloatOnTop ? "pin.fill" : "pin")
                        .foregroundStyle(compactFloatOnTop ? Color.accentColor : .secondary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "compact.float_on_top"))

                Button {
                    compactMode = false
                } label: {
                    Image(systemName: "rectangle.expand.vertical")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "compact.expand_full"))
            }

            HStack(spacing: 6) {
                ForEach(TorrentListFilter.allCases, id: \.self) { filter in
                    let isActive = (selectedFilter ?? .all) == filter
                    let count = viewModel.statusBar.count(matching: filter)
                    Button {
                        selectedFilter = filter
                    } label: {
                        HStack(spacing: 4) {
                            Text(filter.title)
                                .font(.caption.weight(isActive ? .semibold : .regular))
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(isActive ? .primary : .secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            isActive ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1),
                            in: Capsule()
                        )
                        .foregroundStyle(isActive ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func pickDestinationAndMove(for recordID: TorrentRecordID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await viewModel.moveStorage(recordID, to: url.path) }
        }
    }

    private var deleteFilesConfirmationPresented: Binding<Bool> {
        Binding(
            get: { removalConfirmation.isPresented },
            set: { presented in
                if !presented {
                    removalConfirmation.dismiss()
                }
            }
        )
    }

    private func requestDeleteFilesConfirmation(for ids: Set<TorrentRecordID>) {
        removalConfirmation.request(for: ids)
    }

    private func confirmDeleteFilesRemoval(_ request: TorrentRemovalConfirmationRequest) {
        let ids = removalConfirmation.confirm(request)
        guard !ids.isEmpty else { return }
        viewModel.removeIDs(ids, deleteFiles: true)
    }

    private func cancelDeleteFilesRemoval() {
        removalConfirmation.cancel()
    }

    // MARK: - Sidebar

    private var filterSidebar: some View {
        List(selection: Binding(get: { selectedFilter }, set: { selectedFilter = $0 })) {
            Section(String(localized: "torrents.sidebar.library")) {
                ForEach(TorrentListFilter.allCases, id: \.self) { filter in
                        Label(filter.title, systemImage: filter.icon)
                            .badge(viewModel.statusBar.count(matching: filter))
                        .accessibilityLabel(
                            "\(filter.title), \(viewModel.statusBar.count(matching: filter)) " +
                            String(localized: "torrents.accessibility.items")
                        )
                }
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: - Table Filtering & Sorting

    private var filteredTorrents: [TorrentSnapshot] {
        let query = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = query.isEmpty
            ? viewModel.torrents
            : viewModel.torrents.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
        return TorrentListProjection.project(
            candidates,
            filter: selectedFilter ?? .all,
            sortOrder: sortOrder
        )
    }

    private func filesSplitView(availableHeight: CGFloat) -> some View {
        let fixedHeight = FilesPaneSizing.fixedHeight(
            persistedValue: persistedFilesPaneHeight,
            availableHeight: availableHeight
        )
        return ControlledFilesSplitView(
            top: AnyView(
                transferTable
                    .frame(minHeight: FilesPaneSizing.tableMinimumHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            ),
            bottom: AnyView(
                filesPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            ),
            bottomHeight: fixedHeight,
            minimumTopHeight: FilesPaneSizing.tableMinimumHeight,
            minimumBottomHeight: FilesPaneSizing.minimumHeight,
            maximumBottomHeight: FilesPaneSizing.windowMaximumHeight(
                availableHeight: availableHeight
            ),
            onUserResize: { height in
                persistFilesPaneHeight(height, availableHeight: availableHeight)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Files pane sizing (WP13-LIVE-PANE-UX-001)

    private func persistFilesPaneHeight(_ height: CGFloat, availableHeight: CGFloat) {
        guard height.isFinite, availableHeight.isFinite,
              height >= FilesPaneSizing.minimumHeight - 1 else { return }
        let userHeight = FilesPaneSizing.clampedHeight(height, availableHeight: availableHeight)
        persistedFilesPaneHeight = Double(userHeight)
    }

    // MARK: - Table

    private var transferTable: some View {
        Table(filteredTorrents, selection: $viewModel.selection, sortOrder: $sortOrder) {
            TableColumn(String(localized: "torrents.col.name"), value: \.displayName) { torrent in
                TorrentRowNameView(torrent: torrent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityLabel("\(String(localized: "torrents.accessibility.torrent")): \(torrent.displayName)")
            }
            .width(min: 200, ideal: 340)

            TableColumn(String(localized: "torrents.col.state"), value: \.stateSortKey) { torrent in
                Text(Self.stateText(for: torrent))
                    .font(.callout)
                    .foregroundStyle(Self.stateColor(for: torrent))
            }
            .width(min: 80, ideal: 100)

            TableColumn(String(localized: "torrents.col.progress"), value: \.progress.fraction) { torrent in
                HStack(spacing: 6) {
                    ProgressView(value: min(1, max(0, torrent.progress.fraction)))
                        .progressViewStyle(.linear)
                        .tint(Self.progressTint(for: torrent))
                    Text("\(Int(min(1, max(0, torrent.progress.fraction)) * 100))%")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
            }
            .width(min: 112, ideal: 144)

            TableColumn(String(localized: "torrents.col.down"), value: \.rates.downloadBytesPerSec) { torrent in
                Text(Self.compactByteRate(torrent.rates.downloadBytesPerSec))
                    .monospacedDigit()
                    .foregroundStyle(torrent.rates.downloadBytesPerSec > 0 ? .blue : .secondary)
            }
            .width(min: 76, ideal: 92)

            TableColumn(String(localized: "torrents.col.up"), value: \.rates.uploadBytesPerSec) { torrent in
                Text(Self.compactByteRate(torrent.rates.uploadBytesPerSec))
                    .monospacedDigit()
                    .foregroundStyle(torrent.rates.uploadBytesPerSec > 0 ? .green : .secondary)
            }
            .width(min: 76, ideal: 92)

            TableColumn(String(localized: "torrents.col.size"), value: \.progress.totalBytes) { torrent in
                Text(Self.compactSizeText(for: torrent))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 120, ideal: 162)

            TableColumn(String(localized: "torrents.col.eta")) { torrent in
                Text(TorrentListRowProjection(torrent: torrent).etaText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 78)
        }
        .contextMenu(forSelectionType: TorrentRecordID.self) { ids in
            let targetIDs = ids.isEmpty ? viewModel.selection : ids
            let singleTorrent = targetIDs.count == 1
                ? viewModel.torrents.first { $0.id == targetIDs.first }
                : viewModel.selectedTorrent

            Button(String(localized: "torrents.action.pause")) {
                viewModel.pauseIDs(targetIDs)
            }
            .disabled(!viewModel.canPause(targetIDs))

            Button(String(localized: "torrents.action.resume")) {
                viewModel.resumeIDs(targetIDs)
            }
            .disabled(!viewModel.canResume(targetIDs))

            if let singleTorrent {
                Button {
                    Task { await viewModel.toggleSequentialDownload(singleTorrent) }
                } label: {
                    if singleTorrent.limits.sequentialDownload == true {
                        Label(String(localized: "torrents.action.sequential"), systemImage: "checkmark")
                    } else {
                        Text(String(localized: "torrents.action.sequential"))
                    }
                }
            }

            Divider()

            if let singleTorrent {
                Button(String(localized: "torrents.action.recheck")) {
                    Task { await viewModel.requestRecheck(singleTorrent.id) }
                }

                Button(String(localized: "torrents.action.move_storage")) {
                    pickDestinationAndMove(for: singleTorrent.id)
                }
            }

            Button(String(localized: "menu.torrent.reveal")) {
                if let firstID = targetIDs.first {
                    viewModel.revealTorrent(id: firstID)
                } else {
                    viewModel.revealSelected()
                }
            }
            .disabled(targetIDs.isEmpty && viewModel.selectedTorrent == nil)

            Button(String(localized: "menu.torrent.inspector")) {
                if let firstID = targetIDs.first, !viewModel.selection.contains(firstID) {
                    viewModel.select(firstID)
                }
                viewModel.toggleInspector()
            }

            Divider()

            Button(String(localized: "torrents.action.remove")) {
                viewModel.removeIDs(targetIDs, deleteFiles: false)
            }
            .disabled(targetIDs.isEmpty)

            Button(String(localized: "torrents.action.remove_and_delete_files"), role: .destructive) {
                requestDeleteFilesConfirmation(for: targetIDs)
            }
            .disabled(targetIDs.isEmpty)
        } primaryAction: { ids in
            if let firstID = ids.first {
                viewModel.revealTorrent(id: firstID)
            } else if let torrent = viewModel.selectedTorrent {
                viewModel.revealTorrentFolder(torrent)
            }
        }
        .overlay {
            if filteredTorrents.isEmpty {
                emptyState
            }
        }
    }

    // MARK: - Files pane

    private var filesPane: some View {
        Group {
            if viewModel.selectedTorrent == nil {
                panePlaceholder(
                    title: String(localized: "torrents.files.none_selected"),
                    icon: "doc.text"
                )
            } else if viewModel.filesLoading && viewModel.files.isEmpty {
                ProgressView(String(localized: "torrents.files.loading"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.files.isEmpty {
                panePlaceholder(
                    title: String(localized: "torrents.files.empty"),
                    icon: "doc"
                )
            } else {
                fileList
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        // Layer: App (Features).
        // Role: native NSSplitView files pane.
        // Why: the split wrapper owns divider tracking without a hit-test overlay.
    }

    private func panePlaceholder(title: String, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var fileList: some View {
        List(viewModel.files, id: \.relativePath) { entry in
            FileRow(
                entry: entry,
                directoryStack: viewModel.directoryStack,
                onEnter: { viewModel.enterDirectory($0) },
                onUp: { viewModel.goUpDirectory() },
                onToggle: { path, priority in
                    Task { await viewModel.setSelection(path, priority: priority) }
                },
                onOpenFile: { entry in
                    viewModel.openSelectedFile(entry)
                },
                onRevealFile: { entry in
                    viewModel.revealFileInFinder(entry)
                }
            )
        }
        .safeAreaInset(edge: .top) {
            filesHeaderBar
        }
    }

    private var filesHeaderBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // Layer: App (Features).
                // Role: native files pane header bar.
                // Why: remove fake drag icon so header bar relies cleanly on native split view divider.
                if !viewModel.directoryStack.isEmpty {
                    Button(action: { viewModel.goUpDirectory() }) {
                        Label(String(localized: "torrents.files.up"), systemImage: "arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Text(viewModel.directoryStack.joined(separator: " / "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let selected = viewModel.selectedTorrent {
                    Text(String(localized: "torrents.files.header"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(selected.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(String(localized: "torrents.files.header"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "torrents.files.select_all")) {
                    Task { await viewModel.selectAllFiles() }
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Button(String(localized: "torrents.files.deselect_all")) {
                    Task { await viewModel.deselectAllFiles() }
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
            .help(String(localized: "torrents.files.resize_help"))

            Divider()
        }
    }

    // MARK: - Removal recovery (WP-10 Gate 4/9)

    /// Surfaces pending removal batches from a previous session (guided
    /// recovery) and non-completed removal outcomes inline — never silently
    /// discarded. Hidden entirely when there is nothing to report.
    private var removalRecoveryBanner: some View {
        let pending = viewModel.pendingRemovals
        let result = viewModel.lastRemovalResult
        if pending.isEmpty && (result == nil || result?.outcome == .completed) {
            return AnyView(EmptyView())
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                ForEach(pending, id: \.token.rawValue) { summary in
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.displayName.map { "\(String(localized: "remove.pending.title")): \($0)" }
                                ?? String(localized: "remove.pending.title"))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(String(localized: "remove.pending.detail"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(String(localized: "remove.pending.resume")) {
                            viewModel.retryRemoval(summary)
                        }
                        .controlSize(.small)
                        Button(String(localized: "remove.action.remove_from_list")) {
                            viewModel.removeRecordOnly(summary.recordID)
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .contain)
                }
                if let result, result.outcome != .completed {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.removalResultText(result))
                                .font(.subheadline.weight(.medium))
                            if let reason = Self.removalFailureReason(result) {
                                Text(reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                        Button(String(localized: "menu.torrent.reveal")) {
                            viewModel.revealTorrent(id: result.recordID)
                        }
                        .controlSize(.small)
                        Button(String(localized: "remove.action.remove_from_list")) {
                            viewModel.removeRecordOnly(result.recordID)
                        }
                        .controlSize(.small)
                        Button {
                            viewModel.dismissRemovalResult()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(String(localized: "common.close"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
        )
    }

    /// Maps machine-readable failure codes into clear user guidance.
    private static func removalFailureReason(_ result: RemovalBatchResult) -> String? {
        guard let first = result.failedItems.first else { return nil }
        switch first.code {
        case "unavailable_root":
            return String(localized: "remove.reason.unavailable_root")
        case "not_empty":
            return String(localized: "remove.reason.not_empty")
        case "permission_denied":
            return String(localized: "remove.reason.permission_denied")
        case "trash_failed":
            return String(localized: "remove.reason.trash_failed")
        case "unsafe_symlink":
            return String(localized: "remove.reason.unsafe_symlink")
        case "size_mismatch", "identity_changed":
            return String(localized: "remove.reason.file_changed")
        default:
            return nil
        }
    }

    /// Stable, machine-readable outcome text for the recovery banner.
    private static func removalResultText(_ result: RemovalBatchResult) -> String {
        let total = result.trashedItems + result.skippedSharedItems + result.failedItems.count
        switch result.outcome {
        case .completed:
            return String(localized: "remove.result.completed")
        case .partial:
            return String(format: NSLocalizedString("remove.result.partial", comment: ""), result.trashedItems, total, result.failedItems.count)
        case .failed:
            return String(format: NSLocalizedString("remove.result.failed", comment: ""), result.failedItems.count)
        }
    }
    static func versionLabel(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) -> String {
        if let version = infoDictionary?["CFBundleShortVersionString"] as? String,
           !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !version.contains("$") {
            return "Torrentino v\(version)"
        }
        return "Torrentino (dev)"
    }


    // MARK: - Status bar

    private var statusBar: some View {
        let stats = viewModel.statusBar
        return HStack(spacing: 12) {
            if !compactMode {
                Text(Self.versionLabel())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Divider()
                    .frame(height: 12)
            }
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(stats.downloadBytesPerSec > 0 ? .blue : .secondary)
                Text(Self.statusByteRate(stats.downloadBytesPerSec))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(stats.downloadBytesPerSec > 0 ? .primary : .secondary)
            }
            .help(String(localized: "torrents.col.down"))

            HStack(spacing: 4) {
                Image(systemName: "arrow.up")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(stats.uploadBytesPerSec > 0 ? .green : .secondary)
                Text(Self.statusByteRate(stats.uploadBytesPerSec))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(stats.uploadBytesPerSec > 0 ? .primary : .secondary)
            }
            .help(String(localized: "torrents.col.up"))

            if !compactMode {
                Divider()
                    .frame(height: 12)
                Label("\(stats.downloading + stats.seeding)", systemImage: "bolt.circle")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(String(localized: "torrents.status.active"))
                Label("\(stats.paused)", systemImage: "pause.circle")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(String(localized: "torrents.status.paused"))
            }

            Spacer(minLength: 6)

            if let note = viewModel.commandError {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else if let note = viewModel.connectionNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text("\(String(localized: "torrents.status.total")): \(stats.total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(nsImage: AppLogo.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
            Text(String(localized: "empty.no_torrents"))
                .font(.title3.weight(.semibold))
            Text(String(localized: "empty.subtitle"))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - Drag & Drop Handler

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, TorrentDropRouting.isTorrentDropURL(url) else { return }
                    Task { @MainActor in
                        viewModel.importIncomingTorrent(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) ||
                      provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) ||
                      provider.hasItemConformingToTypeIdentifier(UTType.item.identifier) ||
                      provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
                accepted = true
                let typeId = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                    ? UTType.fileURL.identifier
                    : (provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                        ? UTType.url.identifier
                        : (provider.hasItemConformingToTypeIdentifier(UTType.item.identifier)
                            ? UTType.item.identifier
                            : UTType.data.identifier))
                provider.loadItem(forTypeIdentifier: typeId, options: nil) { item, _ in
                    guard let url = Self.fileURL(from: item),
                          TorrentDropRouting.isTorrentDropURL(url) else { return }
                    Task { @MainActor in
                        viewModel.importIncomingTorrent(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    guard let rawText = Self.text(from: item) else { return }
                    let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard MagnetURIRouting.isMagnetURI(text) else { return }
                    Task { @MainActor in
                        // WP22.D9: plain-text drops share the browser route —
                        // present once, inspect, then commit only on confirm.
                        viewModel.presentIncomingMagnet(text)
                    }
                }
            }
        }
        return accepted
    }

    nonisolated private static func fileURL(from item: NSSecureCoding?) -> URL? {
        if let url = item as? URL { return url }
        if let url = item as? NSURL { return url as URL }
        if let data = item as? Data {
            return URL(dataRepresentation: data, relativeTo: nil)
        }
        if let data = item as? NSData {
            return URL(dataRepresentation: data as Data, relativeTo: nil)
        }
        if let string = item as? String {
            if let url = URL(string: string), url.isFileURL { return url }
            return URL(fileURLWithPath: string)
        }
        if let string = item as? NSString {
            let value = string as String
            if let url = URL(string: value), url.isFileURL { return url }
            return URL(fileURLWithPath: value)
        }
        return nil
    }

    /// `.torrent` gate now lives in the dependency-free shared helper
    /// (`TorrentDropRouting`) so the app tests run the identical logic.
    nonisolated private static func text(from item: NSSecureCoding?) -> String? {
        if let text = item as? String { return text }
        if let text = item as? NSString { return text as String }
        if let data = item as? Data { return String(data: data, encoding: .utf8) }
        if let data = item as? NSData { return String(data: data as Data, encoding: .utf8) }
        return nil
    }

    // MARK: - Formatting helpers

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static func byteRate(_ bytesPerSecond: Int64) -> String {
        byteFormatter.string(fromByteCount: bytesPerSecond) + "/s"
    }

    private static func compactByteRate(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond > 0 else { return "—" }
        return byteFormatter.string(fromByteCount: bytesPerSecond) + "/s"
    }

    private static func statusByteRate(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond > 0 else { return "0 KB/s" }
        return byteFormatter.string(fromByteCount: bytesPerSecond) + "/s"
    }

    private static func compactSizeText(for torrent: TorrentSnapshot) -> String {
        let total = max(0, torrent.progress.totalBytes)
        let downloaded = min(max(0, torrent.progress.downloadedBytes), total)
        guard total > 0 else { return "—" }
        if downloaded >= total {
            return byteFormatter.string(fromByteCount: total)
        }
        return "\(byteFormatter.string(fromByteCount: downloaded)) / \(byteFormatter.string(fromByteCount: total))"
    }

    private static func stateColor(for torrent: TorrentSnapshot) -> Color {
        if torrent.health != .healthy { return .orange }
        if torrent.desiredState == .paused { return .secondary }
        switch torrent.activity {
        case .downloading: return .blue
        case .seeding: return .green
        case .checking, .fetchingMetadata, .moving: return .orange
        case .queued: return .teal
        case .pendingAdd, .removing, .idle: return .secondary
        }
    }

    private static func progressTint(for torrent: TorrentSnapshot) -> Color {
        if torrent.health != .healthy { return .orange }
        if torrent.desiredState == .paused { return .secondary }
        if torrent.activity == .seeding || torrent.progress.fraction >= 1.0 { return .green }
        if torrent.activity == .checking || torrent.activity == .fetchingMetadata { return .orange }
        return .accentColor
    }

    private static func stateText(for torrent: TorrentSnapshot) -> String {
        if torrent.desiredState == .paused {
            return String(localized: "torrents.status.paused")
        }
        if torrent.desiredState == .running && torrent.activity == .downloading && torrent.rates.downloadBytesPerSec == 0 && torrent.peers.connected == 0 {
            return String(localized: "torrents.status.connecting")
        }
        switch torrent.activity {
        case .pendingAdd: return String(localized: "torrents.status.pending_add")
        case .fetchingMetadata: return String(localized: "torrents.status.fetching_metadata")
        case .queued: return String(localized: "torrents.status.queued")
        case .checking: return String(localized: "torrents.status.checking")
        case .downloading: return String(localized: "torrents.status.downloading")
        case .seeding: return String(localized: "torrents.status.seeding")
        case .moving: return String(localized: "torrents.status.moving")
        case .removing: return String(localized: "torrents.status.removing")
        case .idle: return String(localized: "torrents.status.idle")
        }
    }
}

/// Native split view wrapper that keeps the files pane at the persisted
/// baseline. AppKit owns divider tracking; only its divider-drag callbacks
/// write the AppStorage value. Selection and file-list updates only replace
/// the hosted content, never the pane position.
private struct ControlledFilesSplitView: NSViewRepresentable {
    let top: AnyView
    let bottom: AnyView
    let bottomHeight: CGFloat
    let minimumTopHeight: CGFloat
    let minimumBottomHeight: CGFloat
    let maximumBottomHeight: CGFloat
    let onUserResize: (CGFloat) -> Void

    func makeCoordinator() -> ControlledNSSplitViewCoordinator {
        ControlledNSSplitViewCoordinator()
    }

    func makeNSView(context: Context) -> ControlledNSSplitView {
        let splitView = ControlledNSSplitView()
        splitView.delegate = context.coordinator
        context.coordinator.onUserResize = onUserResize

        let topView = NSHostingView(rootView: top)
        let bottomView = NSHostingView(rootView: bottom)
        splitView.addArrangedSubview(topView)
        splitView.addArrangedSubview(bottomView)
        splitView.updateFixedHeight(
            bottomHeight,
            minimumTopHeight: minimumTopHeight,
            minimumBottomHeight: minimumBottomHeight,
            maximumBottomHeight: maximumBottomHeight
        )
        return splitView
    }

    func updateNSView(_ splitView: ControlledNSSplitView, context: Context) {
        context.coordinator.onUserResize = onUserResize
        if let topView = splitView.arrangedSubviews.first as? NSHostingView<AnyView> {
            topView.rootView = top
        }
        if let bottomView = splitView.arrangedSubviews.dropFirst().first as? NSHostingView<AnyView> {
            bottomView.rootView = bottom
        }
        splitView.updateFixedHeight(
            bottomHeight,
            minimumTopHeight: minimumTopHeight,
            minimumBottomHeight: minimumBottomHeight,
            maximumBottomHeight: maximumBottomHeight
        )
    }

}

/// AppKit bridge for the SwiftUI `.searchable` field. SwiftUI does not expose
/// an NSResponder binding, so Cmd+F and reconnect/sheet restoration locate the
/// actual search field and make it first responder explicitly.
private struct SearchFieldFocusBridge: NSViewRepresentable {
    let request: Int

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard request > 0 else { return }
        Self.focusFirstResponder(in: nsView.window)
    }

    static func focusFirstResponder() {
        focusFirstResponder(in: NSApp.keyWindow ?? NSApp.mainWindow)
    }

    private static func focusFirstResponder(in window: NSWindow?) {
        guard let window else { return }
        DispatchQueue.main.async {
            guard let searchField = Self.searchField(in: window.contentView) else { return }
            window.makeFirstResponder(searchField)
            searchField.selectText(nil)
        }
    }

    private static func searchField(in view: NSView?) -> NSSearchField? {
        guard let view else { return nil }
        if let searchField = view as? NSSearchField { return searchField }
        for child in view.subviews {
            if let searchField = searchField(in: child) { return searchField }
        }
        return nil
    }
}

// MARK: - Sidebar filters

private extension TorrentStatusBarModel {
    func count(matching filter: TorrentListFilter) -> Int {
        switch filter {
        case .all: return total
        case .downloading: return downloading
        case .seeding: return seeding
        case .paused: return paused
        }
    }

    func matches(_ torrent: TorrentSnapshot, _ filter: TorrentListFilter) -> Bool {
        filter.matches(torrent)
    }
}

// MARK: - File row

private struct FileRow: View {
    let entry: FileEntry
    let directoryStack: [String]
    let onEnter: (String) -> Void
    let onUp: () -> Void
    let onToggle: (String, FileSelectionPriority) -> Void
    let onOpenFile: (FileEntry) -> Void
    let onRevealFile: (FileEntry) -> Void
    @State private var isHovered = false

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static func byteCount(_ bytes: Int64) -> String {
        byteFormatter.string(fromByteCount: bytes)
    }

    var body: some View {
        HStack(spacing: 8) {
            switch entry.kind {
            case .directory:
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text(entry.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if isHovered {
                    Button {
                        onRevealFile(entry)
                    } label: {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "menu.torrent.reveal"))
                }
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            case .file:
                Image(systemName: Self.fileIcon(for: entry.name))
                    .foregroundStyle(entry.selection == .skip ? .tertiary : .secondary)
                    .accessibilityHidden(true)
                Text(entry.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(entry.selection == .skip ? .secondary : .primary)
                Spacer()
                if isHovered {
                    HStack(spacing: 6) {
                        Button {
                            onOpenFile(entry)
                        } label: {
                            Image(systemName: "arrow.up.forward.app")
                        }
                        .buttonStyle(.borderless)
                        .help(String(localized: "torrents.files.open"))
                        .accessibilityLabel(String(localized: "torrents.files.open"))

                        Button {
                            onRevealFile(entry)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .help(String(localized: "menu.torrent.reveal"))
                        .accessibilityLabel(String(localized: "menu.torrent.reveal"))
                    }
                    .foregroundStyle(.secondary)
                }
                if entry.selection == .skip {
                    Text(String(localized: "torrents.files.skipped"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else if let fraction = entry.progressFraction {
                    if fraction >= 1.0 {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        HStack(spacing: 4) {
                            ProgressView(value: fraction)
                                .progressViewStyle(.linear)
                                .frame(width: 44)
                            Text("\(Int(fraction * 100))%")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                        }
                    }
                }
                Text(Self.byteCount(entry.sizeBytes))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Toggle("", isOn: Binding(
                    get: { entry.selection != .skip },
                    set: { onToggle(entry.relativePath, $0 ? .normal : .skip) }
                ))
                .labelsHidden()
                .accessibilityLabel("\(String(localized: "torrents.files.selection")): \(entry.relativePath)")
                .toggleStyle(.checkbox)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(count: 2) {
            if entry.kind == .directory {
                onEnter(entry.name)
            } else {
                onOpenFile(entry)
            }
        }
        .contextMenu {
            if entry.kind == .directory {
                Button(String(localized: "torrents.files.open_folder")) {
                    onEnter(entry.name)
                }
                Button(String(localized: "menu.torrent.reveal")) {
                    onRevealFile(entry)
                }
            } else {
                Button(String(localized: "torrents.files.open")) {
                    onOpenFile(entry)
                }
                Button(String(localized: "menu.torrent.reveal")) {
                    onRevealFile(entry)
                }
                Divider()
                if entry.selection == .skip {
                    Button(String(localized: "torrents.files.download")) {
                        onToggle(entry.relativePath, .normal)
                    }
                } else {
                    Button(String(localized: "torrents.files.skip")) {
                        onToggle(entry.relativePath, .skip)
                    }
                }
            }
        }
    }

    private static func fileIcon(for name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "mkv", "mp4", "mov", "avi", "m4v", "webm", "ts":
            return "film"
        case "flac", "mp3", "m4a", "wav", "aac", "ogg", "opus", "alac":
            return "music.note"
        case "srt", "ass", "ssa", "vtt", "sub":
            return "captions.bubble"
        case "jpg", "jpeg", "png", "webp", "gif", "heic":
            return "photo"
        case "zip", "rar", "7z", "tar", "gz", "dmg", "iso":
            return "archivebox"
        case "pdf", "epub", "txt", "nfo", "md":
            return "doc.text"
        default:
            return "doc.fill"
        }
    }
}

private struct TorrentRowNameView: View {
    let torrent: TorrentSnapshot

    var body: some View {
        HStack(spacing: 7) {
            statusIcon
                .font(.caption)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(torrent.displayName)
                .lineLimit(1)
                .truncationMode(.middle)
            if torrent.limits.sequentialDownload == true {
                Image(systemName: "text.line.first.and.arrowtriangle.forward")
                    .font(.caption2)
                    .foregroundStyle(.teal)
                    .help(String(localized: "torrents.action.sequential"))
            }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if torrent.health != .healthy {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else if torrent.desiredState == .paused {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.secondary)
        } else {
            switch torrent.activity {
            case .downloading:
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.blue)
            case .seeding:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .queued:
                Image(systemName: "clock.fill")
                    .foregroundStyle(.teal)
            case .checking, .fetchingMetadata, .moving:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
            default:
                Image(systemName: "circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Compact Mode Card & Window Geometry Bridge

private struct CompactTorrentCard: View {
    let torrent: TorrentSnapshot
    let isSelected: Bool
    let isFilesExpanded: Bool
    let files: [FileEntry]
    let filesLoading: Bool
    let directoryStack: [String]
    let onSelect: () -> Void
    let onDoubleClick: () -> Void
    let onPauseResume: () -> Void
    let onReveal: () -> Void
    let onToggleSequential: () -> Void
    let onRecheck: () -> Void
    let onMoveStorage: () -> Void
    let onInspector: () -> Void
    let onRemove: () -> Void
    let onRemoveAndDelete: () -> Void
    let onEnterDirectory: (String) -> Void
    let onUpDirectory: () -> Void
    let onToggleFile: (String, FileSelectionPriority) -> Void
    let onOpenFile: (FileEntry) -> Void
    let onRevealFile: (FileEntry) -> Void
    let onSelectAllFiles: () -> Void
    let onDeselectAllFiles: () -> Void

    @State private var isHovered = false

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TorrentRowNameView(torrent: torrent)
                        .font(.callout.weight(.medium))
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        Button(action: onPauseResume) {
                            Image(systemName: torrent.desiredState == .paused ? "play.fill" : "pause.fill")
                                .font(.caption)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.borderless)
                        .help(String(localized: torrent.desiredState == .paused ? "torrents.action.resume" : "torrents.action.pause"))

                        Button(action: onReveal) {
                            Image(systemName: "folder")
                                .font(.caption)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.borderless)
                        .help(String(localized: "menu.torrent.reveal"))

                        Image(systemName: isFilesExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 22)
                    }
                    .foregroundStyle(.secondary)
                }

                ProgressView(value: min(1, max(0, torrent.progress.fraction)))
                    .progressViewStyle(.linear)
                    .tint(progressTint)
                    .controlSize(.small)

                HStack(spacing: 6) {
                    Text(telemetryLine)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text("\(Int(min(1, max(0, torrent.progress.fraction)) * 100))%")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(progressTint)
                }
            }
            .padding(10)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                onDoubleClick()
            }
            .onTapGesture(count: 1) {
                onSelect()
            }

            if isFilesExpanded {
                Divider()
                compactFilesDrawer
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected || isHovered
                    ? Color(nsColor: .controlBackgroundColor)
                    : Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(String(localized: torrent.desiredState == .paused ? "torrents.action.resume" : "torrents.action.pause")) {
                onPauseResume()
            }
            Button {
                onToggleSequential()
            } label: {
                if torrent.limits.sequentialDownload == true {
                    Label(String(localized: "torrents.action.sequential"), systemImage: "checkmark")
                } else {
                    Text(String(localized: "torrents.action.sequential"))
                }
            }
            Divider()
            Button(String(localized: "torrents.action.recheck"), action: onRecheck)
            Button(String(localized: "torrents.action.move_storage"), action: onMoveStorage)
            Button(String(localized: "menu.torrent.reveal"), action: onReveal)
            Button(String(localized: "menu.torrent.inspector"), action: onInspector)
            Divider()
            Button(String(localized: "torrents.action.remove"), action: onRemove)
            Button(String(localized: "torrents.action.remove_and_delete_files"), role: .destructive, action: onRemoveAndDelete)
        }
    }

    private var compactFilesDrawer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if !directoryStack.isEmpty {
                    Button(action: onUpDirectory) {
                        Label(String(localized: "torrents.files.up"), systemImage: "arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    Text(directoryStack.joined(separator: " / "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(String(localized: "torrents.files.header"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "torrents.files.select_all"), action: onSelectAllFiles)
                    .buttonStyle(.borderless)
                    .font(.caption2)
                Button(String(localized: "torrents.files.deselect_all"), action: onDeselectAllFiles)
                    .buttonStyle(.borderless)
                    .font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            if filesLoading && files.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Spacer()
                }
                .padding(.vertical, 10)
            } else if files.isEmpty {
                Text(String(localized: "torrents.files.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(files, id: \.relativePath) { entry in
                            FileRow(
                                entry: entry,
                                directoryStack: directoryStack,
                                onEnter: onEnterDirectory,
                                onUp: onUpDirectory,
                                onToggle: onToggleFile,
                                onOpenFile: onOpenFile,
                                onRevealFile: onRevealFile
                            )
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .frame(maxHeight: 190)
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
    }

    private var progressTint: Color {
        if torrent.health != .healthy { return .orange }
        if torrent.desiredState == .paused { return .secondary }
        if torrent.activity == .seeding || torrent.progress.fraction >= 1.0 { return .green }
        if torrent.activity == .checking || torrent.activity == .fetchingMetadata { return .orange }
        return .accentColor
    }

    private var telemetryLine: String {
        var parts: [String] = []
        let total = max(0, torrent.progress.totalBytes)
        let downloaded = min(max(0, torrent.progress.downloadedBytes), total)
        if total > 0 {
            if downloaded >= total {
                parts.append(Self.byteFormatter.string(fromByteCount: total))
            } else {
                parts.append("\(Self.byteFormatter.string(fromByteCount: downloaded)) / \(Self.byteFormatter.string(fromByteCount: total))")
            }
        }
        if torrent.rates.downloadBytesPerSec > 0 {
            parts.append("↓ \(Self.byteFormatter.string(fromByteCount: torrent.rates.downloadBytesPerSec))/s")
        }
        if torrent.rates.uploadBytesPerSec > 0 {
            parts.append("↑ \(Self.byteFormatter.string(fromByteCount: torrent.rates.uploadBytesPerSec))/s")
        }
        let eta = TorrentListRowProjection(torrent: torrent).etaText
        if eta != "—" {
            parts.append(eta)
        }
        if parts.count <= 1 {
            if torrent.desiredState == .paused {
                parts.append(String(localized: "torrents.status.paused"))
            } else if torrent.activity == .seeding {
                parts.append(String(localized: "torrents.status.seeding"))
            } else if torrent.activity == .queued {
                parts.append(String(localized: "torrents.status.queued"))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// Manages smooth window resize + saved full/compact geometry + optional
/// Float-on-Top window level when switching between Full and Compact Mode.
struct WindowModeGeometryBridge: NSViewRepresentable {
    let compactMode: Bool
    let floatOnTop: Bool

    final class Coordinator {
        var lastCompactMode: Bool?
        var savedFullSize = NSSize(width: 960, height: 580)
        var savedCompactSize = NSSize(width: 430, height: 520)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            let coordinator = context.coordinator
            window.level = (compactMode && floatOnTop) ? .floating : .normal

            if let previous = coordinator.lastCompactMode, previous != compactMode {
                let currentFrame = window.frame
                if previous {
                    coordinator.savedCompactSize = currentFrame.size
                } else {
                    coordinator.savedFullSize = currentFrame.size
                }

                let targetSize = compactMode ? coordinator.savedCompactSize : coordinator.savedFullSize
                let newOriginY = currentFrame.maxY - targetSize.height
                let targetFrame = NSRect(
                    x: currentFrame.origin.x,
                    y: newOriginY,
                    width: targetSize.width,
                    height: targetSize.height
                )
                window.minSize = compactMode
                    ? NSSize(width: 360, height: 320)
                    : NSSize(width: 860, height: 520)
                window.setFrame(targetFrame, display: true, animate: true)
            } else if coordinator.lastCompactMode == nil {
                window.minSize = compactMode
                    ? NSSize(width: 360, height: 320)
                    : NSSize(width: 860, height: 520)
                if compactMode && window.frame.width > 540 {
                    let currentFrame = window.frame
                    let targetSize = coordinator.savedCompactSize
                    let targetFrame = NSRect(
                        x: currentFrame.origin.x,
                        y: currentFrame.maxY - targetSize.height,
                        width: targetSize.width,
                        height: targetSize.height
                    )
                    window.setFrame(targetFrame, display: true, animate: false)
                }
            }
            coordinator.lastCompactMode = compactMode
        }
    }
}
