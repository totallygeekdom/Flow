import AppKit
import FlowCore
import SwiftUI

struct LocalMediaPage: Hashable {}

/// Android's Local media screen as on a tablet, for videos (music comes later): search, sort and
/// filters, folders, a continue-watching row, grid or list, and file actions.
struct LocalMediaView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @State private var store = LocalMediaStore.shared
    @State private var query = ""
    @State private var openFolderId: String?
    @State private var selecting = false
    @State private var selected: Set<Int64> = []
    @State private var details: LocalFile?
    @State private var width: CGFloat = 0
    // Android keeps the sort and filters between visits, not the search.
    @AppStorage("localSort", store: .standard) private var sort = "DATE_ADDED"
    @AppStorage("localLengthFilter", store: .standard) private var length = "ANY"
    @AppStorage("localQualityFilter", store: .standard) private var quality = "ANY"
    @AppStorage("localPortraitOnly", store: .standard) private var portraitOnly = false
    @AppStorage("localUnwatchedOnly", store: .standard) private var unwatchedOnly = false
    @AppStorage("localFoldersView", store: .standard) private var foldersView = false
    /// Unset, a wide window shows a grid and a narrow one a list.
    @AppStorage("localVideosAsGrid", store: .standard) private var gridChoice: Bool?

    private var asGrid: Bool { gridChoice ?? (width >= 600) }
    private var twoPane: Bool { foldersView && width >= 840 && query.isEmpty }

    private var state: LocalState {
        let played = Dictionary(
            library.data.history.filter { LocalMedia.isLocal($0.id) }
                .map { ($0.id, (fraction: $0.progress, at: $0.watchedAt)) },
            uniquingKeysWith: { first, _ in first })
        let choice = LocalChoice(query: query, sort: sort, length: length, quality: quality,
                                 portraitOnly: portraitOnly, unwatchedOnly: unwatchedOnly,
                                 foldersView: foldersView, openFolderId: openFolderId)
        return LocalRules.state(store.files, choice: choice, hidden: store.hiddenFolders, played: played)
    }

    var body: some View {
        let state = self.state
        Group {
            if store.folders.isEmpty {
                ContentUnavailableView {
                    Label("Local media", systemImage: "play.rectangle.on.rectangle")
                } description: {
                    Text("Choose the folders whose videos Flow should show. Flow can read MP4, M4V, MOV and 3GP files.")
                } actions: {
                    Button("Add Folder…") { store.addFolders() }
                        .buttonStyle(.glassProminent)
                        .clickable()
                }
            } else {
                VStack(spacing: 0) {
                    // The folders lie over the videos' left side, so that macOS's own blur behind
                    // the title bar runs across both.
                    content(state, showsFolders: !twoPane && state.listsFolders)
                        .contentMargins(.leading, twoPane ? 320 : 0, for: .scrollContent)
                        .overlay(alignment: .leading) {
                            if twoPane {
                                ScrollView { folderList(state).padding() }
                                    .frame(width: 320)
                                    // The videos' blur behind the title bar already covers this.
                                    .scrollEdgeEffectHidden(true, for: .top)
                            }
                        }
                        .topBar { filterBar(state) }
                    if selecting { selectionBar(state) }
                }
                .backWithin(active: openFolderId != nil && !twoPane, close: { openFolderId = nil }) {
                    ScrollView { folderList(state).padding() }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .pageTitle("Local media")
        .searchable(text: $query, prompt: "Search local files")
        .pageToolbar { toolbar(state) }
        .task { store.refresh() }
        // Beside the folder list, the first folder is open.
        .onChange(of: "\(twoPane) \(state.folders.map(\.id))", initial: true) {
            if twoPane, !state.folders.contains(where: { $0.id == openFolderId }) {
                openFolderId = state.folders.first?.id
            }
        }
        .onChange(of: query) { if !query.isEmpty { openFolderId = nil } }
        .sheet(item: $details) { LocalFileDetails(file: $0) }
    }

    @ToolbarContentBuilder
    private func toolbar(_ state: LocalState) -> some ToolbarContent {
        ToolbarItemGroup {
            Button { gridChoice = !asGrid } label: {
                Image(systemName: asGrid ? "list.bullet" : "square.grid.2x2")
            }
            .hoverHelp(asGrid ? "Show as a list" : "Show as a grid")
            Button {
                selecting.toggle()
                selected = []
            } label: {
                Image(systemName: selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .hoverHelp(selecting ? "Stop selecting" : "Select")
            .disabled(state.items.isEmpty)
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .hoverHelp("Rescan")
            Menu {
                Button("Add Folder…") { store.addFolders() }
                if !store.folders.isEmpty {
                    Menu("Remove Folder") {
                        ForEach(store.folders, id: \.self) { folder in
                            Button(folder.lastPathComponent) { store.removeFolder(folder) }
                        }
                    }
                }
                if !store.hiddenFolders.isEmpty {
                    Menu("Show Hidden Folder") {
                        ForEach(store.hiddenFolders, id: \.self) { path in
                            Button(URL(fileURLWithPath: path).lastPathComponent) { store.setHidden(path, false) }
                        }
                    }
                }
            } label: {
                Image(systemName: "folder.badge.gearshape")
            }
            .hoverHelp("Folders")
        }
    }

    private static let sorts = [("DATE_ADDED", "Date added"), ("NAME", "Name"), ("LENGTH", "Length"),
                                ("SIZE", "Size"), ("RECENTLY_PLAYED", "Recently played")]
    private static let lengths = [("ANY", "Any length"), ("SHORT", "Under 4 minutes"),
                                  ("MEDIUM", "4 to 20 minutes"), ("LONG", "Over 20 minutes")]
    private static let qualities = [("ANY", "Any quality"), ("SD", "SD"), ("HD", "HD"),
                                    ("FULL_HD", "Full HD"), ("UHD", "4K")]

    private func filterBar(_ state: LocalState) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                Picker("View", selection: Binding(get: { foldersView }, set: { foldersView = $0; openFolderId = nil })) {
                    Text("All").tag(false)
                    Text("Folders").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                FilterMenu(title: "Sort", current: Self.sorts.first { $0.0 == sort }?.1 ?? "Sort", selection: $sort) {
                    ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) }
                }
                FilterMenu(title: "Length", current: Self.lengths.first { $0.0 == length }?.1 ?? "Length",
                           selection: $length) {
                    ForEach(Self.lengths, id: \.0) { Text($0.1).tag($0.0) }
                }
                FilterMenu(title: "Quality", current: Self.qualities.first { $0.0 == quality }?.1 ?? "Quality",
                           selection: $quality) {
                    ForEach(Self.qualities, id: \.0) { Text($0.1).tag($0.0) }
                }
                FlowChip("Portrait", isSelected: portraitOnly) { portraitOnly.toggle() }
                FlowChip("Unwatched", isSelected: unwatchedOnly) { unwatchedOnly.toggle() }
            }
            .fixedSize()
            .clickable()
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func content(_ state: LocalState, showsFolders: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let folder = state.folders.first(where: { $0.id == openFolderId }), !twoPane {
                    // Back is in the title bar.
                    Text(folder.name).font(.title2.bold())
                }
                if showsFolders {
                    folderList(state)
                } else {
                    if openFolderId == nil, query.isEmpty, !state.isFiltering, !state.continueWatching.isEmpty {
                        Text("Continue watching").font(.headline)
                        ScrollView(.horizontal) {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(state.continueWatching) { file in
                                    cell(file, in: state.continueWatching, state: state, grid: true).frame(width: 220)
                                }
                            }
                        }
                        .pageRow(margin: twoPane ? 0 : 16)
                    }
                    if state.items.isEmpty {
                        if store.isScanning {
                            ProgressView("Looking through your folders…").frame(maxWidth: .infinity, minHeight: 240)
                        } else if state.totalCount == 0 {
                            ContentUnavailableView("No videos found", systemImage: "play.rectangle",
                                                   description: Text("Videos in the folders you added will appear here."))
                        } else {
                            ContentUnavailableView("No matches", systemImage: "magnifyingglass")
                        }
                    } else {
                        playRow(state.items)
                        if asGrid {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16, alignment: .top)], spacing: 20) {
                                ForEach(state.items) { cell($0, in: state.items, state: state, grid: true) }
                            }
                        } else {
                            LazyVStack(alignment: .leading) {
                                ForEach(state.items) { cell($0, in: state.items, state: state, grid: false) }
                            }
                        }
                    }
                }
                if state.hiddenCount > 0 {
                    Text("\(state.hiddenCount) hidden. Show them again from the folders menu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pageToolbar {
            if openFolderId != nil && !twoPane {
                ToolbarItem(placement: .navigation) {
                    IconButton("Back to all folders", systemImage: "chevron.left") { openFolderId = nil }
                }
            }
        }
    }

    private func folderList(_ state: LocalState) -> some View {
        LazyVStack(spacing: 4) {
            ForEach(state.folders) { folder in
                Button { openFolderId = folder.id } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder").font(.title2)
                        VStack(alignment: .leading) {
                            Text(folder.name)
                            Text("\(folder.count) video\(folder.count == 1 ? "" : "s") · \(folder.sizeBytes.formatted(.byteCount(style: .file)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(folder.id == openFolderId ? Color.accentColor.opacity(0.2) : Color.clear,
                                in: .rect(cornerRadius: Design.rowThumbnailRadius, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Hide Folder") { hide(folder.id) } }
                .clickable()
            }
        }
    }

    private func playRow(_ files: [LocalFile]) -> some View {
        HStack {
            Text("\(files.count) video\(files.count == 1 ? "" : "s")").foregroundStyle(.secondary)
            Spacer()
            Button { play(files, from: 0) } label: { Label("Play all", systemImage: "play.fill") }
                .clickable()
            Button { play(files, from: 0, shuffle: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                .clickable()
        }
    }

    private func cell(_ file: LocalFile, in list: [LocalFile], state: LocalState, grid: Bool) -> some View {
        Button {
            if selecting {
                if selected.remove(file.id) == nil { selected.insert(file.id) }
            } else {
                play(list, from: list.firstIndex(of: file) ?? 0)
            }
        } label: {
            Group {
                if grid {
                    VideoCard(video: file.video, badge: nil, reason: state.newIds.contains(file.id) ? "New" : nil)
                } else {
                    VideoRow(video: file.video)
                }
            }
            .overlay(alignment: .topLeading) {
                if selecting {
                    Image(systemName: selected.contains(file.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .clickable()
        .contextMenu {
            Button("Play Next") {
                if let start = playerController.queue.playNext(file.video, playing: playerController.nowPlaying) {
                    appState.open(start)
                }
            }
            Button("Add to Queue") { addToQueue([file]) }
            ShareLink("Share…", item: file.url)
            Button("Details") { details = file }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Divider()
            Button("Hide Folder “\(file.folderName)”") { hide(file.folderId) }
            Button("Move to Trash", role: .destructive) { trash([file]) }
        }
    }

    private func selectionBar(_ state: LocalState) -> some View {
        let picked = state.items.filter { selected.contains($0.id) }
        return HStack {
            Text("\(picked.count) selected")
            Button("Select All") {
                selected = selected.count == state.items.count ? [] : Set(state.items.map(\.id))
            }
            Spacer()
            Group {
                Button("Add to Queue") {
                    addToQueue(picked)
                    selecting = false
                }
                ShareLink("Share…", items: picked.map(\.url))
                Button("Move to Trash", role: .destructive) {
                    trash(picked)
                    selecting = false
                }
            }
            .disabled(picked.isEmpty)
        }
        .clickable()
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect()
        .padding()
    }

    private func play(_ files: [LocalFile], from index: Int, shuffle: Bool = false) {
        let start = playerController.queue.set(files.map(\.video), startIndex: index, title: "Local media",
                                               shuffle: shuffle)
        if let start { appState.open(start) }
    }

    private func addToQueue(_ files: [LocalFile]) {
        for file in files {
            if let start = playerController.queue.add(file.video, playing: playerController.nowPlaying) {
                appState.open(start)
            }
        }
    }

    private func hide(_ folderId: String) {
        store.setHidden(folderId, true)
        if openFolderId == folderId { openFolderId = nil }
    }

    /// The Trash can be emptied or undone in Finder, so there's no second question.
    private func trash(_ files: [LocalFile]) {
        _ = store.trash(files)
        selected = []
    }
}

private struct LocalFileDetails: View {
    let file: LocalFile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Title", file.title)
                row("Folder", file.folderId)
                if file.width > 0 { row("Resolution", "\(file.width) × \(file.height)") }
                if let duration = file.video.formattedDuration { row("Duration", duration) }
                row("File size", file.sizeBytes.formatted(.byteCount(style: .file)))
                row("Added", file.dateAdded.formatted(date: .abbreviated, time: .shortened))
                if !file.artist.isEmpty { row("Artist", file.artist) }
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .clickable()
            }
        }
        .padding(20)
        .frame(width: 440)
        .textSelection(.enabled)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
