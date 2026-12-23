import SwiftUI
import FlowCore

/// A "Add to Playlist" menu: your playlists with a checkmark on the ones holding `video`,
/// then "New Playlist…". Works in context menus and as a toolbar-style button.
struct AddToPlaylistMenu<Label: View>: View {
    let video: Video
    let label: Label

    @Environment(LibraryModel.self) private var library

    init(video: Video, label: Label) {
        self.video = video
        self.label = label
    }

    var body: some View {
        Menu {
            ForEach(library.data.userPlaylists) { playlist in
                Button {
                    library.togglePlaylistMembership(video, in: playlist.id)
                } label: {
                    if playlist.contains(video.id) {
                        SwiftUI.Label(playlist.name, systemImage: "checkmark")
                    } else {
                        Text(playlist.name)
                    }
                }
            }
            if !library.data.userPlaylists.isEmpty { Divider() }
            Button("New Playlist…") { library.nameRequest = PlaylistNameRequest(adding: video) }
        } label: {
            label
        }
    }
}

extension AddToPlaylistMenu where Label == Text {
    /// The plain text version, for context menus.
    init(video: Video) {
        self.init(video: video, label: Text("Add to Playlist"))
    }
}

/// A playlist you made: Android's playlist page with search, sort, drag to reorder, selecting
/// several, downloading, sharing and exporting.
struct UserPlaylistView: View {
    let playlistId: String

    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @Environment(DownloadManager.self) private var downloads
    @State private var confirmingDelete = false
    @State private var editing = false
    @State private var choosingCover = false
    @State private var query = ""
    @State private var order = PlaylistOrder.manual
    @State private var selecting = false
    @State private var selected: Set<String> = []

    private var playlist: UserPlaylist? { library.data.userPlaylists.first { $0.id == playlistId } }

    var body: some View {
        if let playlist {
            let videos = order.sorted(playlist.videos)
            let shown = videos.matchingPlaylistSearch(query)
            PlaylistPanes {
                header(playlist, videos: videos)
            } rows: { showsHeader in
                List {
                    if showsHeader { header(playlist, videos: videos).padding(.vertical, 8) }
                    if !playlist.videos.isEmpty {
                        PlaylistListControls(query: $query, order: $order, isLocal: true)
                    }
                    if playlist.videos.isEmpty {
                        Text("Add videos from the Add to Playlist button on a video.").foregroundStyle(.secondary)
                    } else if shown.isEmpty {
                        Text("No results found for \"\(query)\"").foregroundStyle(.secondary)
                    }
                    ForEach(shown) { video in
                        row(video, playlist: playlist, videos: videos)
                    }
                    // Dragging only means something in your own order, with every video on screen.
                    .onMove(perform: order == .manual && query.isEmpty && !selecting ? { from, to in
                        var ids = videos.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        library.reorderPlaylist(playlist.id, videoIds: ids)
                    } : nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting { selectionBar(playlist, shown: shown) }
            }
            .navigationTitle(playlist.name)
            .toolbar {
                if !playlist.videos.isEmpty {
                    IconButton(selecting ? "Done selecting" : "Select videos",
                               systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle") {
                        selecting.toggle()
                        selected = []
                    }
                }
            }
            .onAppear { order = PlaylistOrder.stored(for: playlist.id) }
            .onChange(of: order) { order.store(for: playlist.id) }
            .sheet(isPresented: $editing) { PlaylistEditSheet(playlist: playlist) }
            .sheet(isPresented: $choosingCover) { PlaylistCoverSheet(playlistId: playlist.id) }
            .confirmationDialog("Delete \"\(playlist.name)\"?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    library.deletePlaylist(playlist.id)
                    appState.goBack()
                }
            } message: {
                Text("The videos stay on YouTube; only this list goes away.")
            }
        } else {
            ContentUnavailableView("Playlist Deleted", systemImage: "trash")
        }
    }

    private func header(_ playlist: UserPlaylist, videos: [Video]) -> some View {
        PlaylistHeader(title: playlist.name, details: "\(playlist.videos.count) videos",
                       about: playlist.description, coverURL: playlist.coverURL) {
            if !videos.isEmpty {
                HStack {
                    Button("Play All", systemImage: "play.fill") { play(videos, from: 0, title: playlist.name) }
                        .buttonStyle(.borderedProminent)
                        .clickable()
                    Button("Shuffle", systemImage: "shuffle") {
                        play(videos, from: Int.random(in: videos.indices), title: playlist.name, shuffle: true)
                    }
                    .clickable()
                }
            }
            HStack(spacing: 10) {
                if !videos.isEmpty {
                    PlaylistDownloadButton(id: playlist.id, title: playlist.name, videos: playlist.videos, iconOnly: true)
                    AddAllMenu(videos: videos)
                    let export = PlaylistExport(name: playlist.name, videos: playlist.videos)
                    ShareLink(item: export, preview: SharePreview(export.fileName)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .tooltip("Share")
                    .clickable()
                }
                Menu {
                    Button("Export…") { PlaylistExport(name: playlist.name, videos: playlist.videos).save() }
                        .disabled(playlist.videos.isEmpty)
                    Button("Edit Playlist…") { editing = true }
                    Button("Change Cover…") { choosingCover = true }
                    Button("Delete Playlist", role: .destructive) { confirmingDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .tooltip("More options")
                .clickable()
            }
        }
    }

    private func row(_ video: Video, playlist: UserPlaylist, videos: [Video]) -> some View {
        let index = videos.firstIndex { $0.id == video.id } ?? 0
        return Button {
            if selecting {
                selected.formSymmetricDifference([video.id])
            } else {
                play(videos, from: index, title: playlist.name)
            }
        } label: {
            HStack {
                if selecting {
                    Image(systemName: selected.contains(video.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.tint)
                }
                PlaylistRow(number: index + 1, video: video)
            }
        }
        .buttonStyle(.plain)
        .clickable()
        .contextMenu {
            VideoMenuItems(video: video) {
                if order == .manual {
                    Button("Move to Top", systemImage: "arrow.up.to.line") { move(video.id, toStart: true, in: playlist) }
                    Button("Move to Bottom", systemImage: "arrow.down.to.line") { move(video.id, toStart: false, in: playlist) }
                }
                Button("Remove from Playlist", systemImage: "text.badge.minus", role: .destructive) {
                    library.removeFromPlaylist([video.id], from: playlist.id)
                }
            }
        }
    }

    private func selectionBar(_ playlist: UserPlaylist, shown: [Video]) -> some View {
        HStack {
            Text("\(selected.count) selected")
            Button(shown.allSatisfy { selected.contains($0.id) } ? "Select None" : "Select All") {
                let ids = Set(shown.map(\.id))
                if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
            }
            .clickable()
            Spacer()
            Button("Download", systemImage: "arrow.down.circle") {
                for video in playlist.videos where selected.contains(video.id) { downloads.start(video) }
                selecting = false
            }
            .disabled(selected.isEmpty)
            .clickable()
            Button("Remove", systemImage: "trash", role: .destructive) {
                library.removeFromPlaylist(selected, from: playlist.id)
                selected = []
                selecting = false
            }
            .disabled(selected.isEmpty)
            .clickable()
        }
        .padding()
        .background(.bar)
    }

    private func move(_ videoId: String, toStart: Bool, in playlist: UserPlaylist) {
        var ids = playlist.videos.map(\.id).filter { $0 != videoId }
        ids.insert(videoId, at: toStart ? 0 : ids.count)
        library.reorderPlaylist(playlist.id, videoIds: ids)
    }

    private func play(_ videos: [Video], from index: Int, title: String, shuffle: Bool = false) {
        let start = playerController.queue.set(videos, startIndex: index, title: title, shuffle: shuffle)
        if let start { appState.path.append(start) }
    }
}
