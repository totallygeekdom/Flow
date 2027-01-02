import SwiftUI
import FlowCore

/// Android's "Save to" choices as a standard menu: Watch Later, your playlists with a checkmark
/// on the ones holding `video`, then "New Playlist…". Picking one adds or removes it.
struct SaveMenuItems: View {
    let video: Video
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Toggle("Watch Later", isOn: Binding(
            get: { library.isInWatchLater(video) },
            set: { _ in library.toggleWatchLater(video) }
        ))
        ForEach(library.data.userPlaylists) { playlist in
            Toggle(playlist.name, isOn: Binding(
                get: { playlist.contains(video.id) },
                set: { _ in library.togglePlaylistMembership(video, in: playlist.id) }
            ))
        }
        Divider()
        Button("New Playlist…") { library.nameRequest = PlaylistNameRequest(adding: video) }
    }
}

/// The lists Android shows on its playlist page that live on this Mac.
enum LocalList: Hashable {
    case playlist(String), watchLater, liked
}

/// A playlist you made, Watch Later or Liked Videos: Android's playlist page with search, sort,
/// drag to reorder, selecting several, downloading, sharing and exporting.
struct UserPlaylistView: View {
    let list: LocalList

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

    private var playlist: UserPlaylist? {
        switch list {
        case .playlist(let id): library.data.userPlaylists.first { $0.id == id }
        // Android's ids for these two, which is also what their sort order is stored under.
        case .watchLater: UserPlaylist(id: "watch_later", name: "Watch Later", videos: library.data.watchLater)
        case .liked: UserPlaylist(id: "liked", name: "Liked Videos", videos: library.data.liked)
        }
    }

    /// Only your own playlists can be renamed, given a cover or deleted.
    private var isPlaylist: Bool { if case .playlist = list { true } else { false } }

    /// Downloads of these two were already filed under their names.
    private func downloadId(_ playlist: UserPlaylist) -> String { isPlaylist ? playlist.id : playlist.name }

    private var removeTitle: String {
        switch list {
        case .playlist: "Remove from Playlist"
        case .watchLater: "Remove from Watch Later"
        case .liked: "Remove Like"
        }
    }

    private func remove(_ ids: Set<String>, from playlist: UserPlaylist) {
        switch list {
        case .playlist: library.removeWithUndo(ids, from: playlist.id)
        case .watchLater: library.removeFromWatchLater(ids)
        case .liked: library.removeLikes(ids)
        }
    }

    var body: some View {
        if let playlist {
            let videos = order.sorted(playlist.videos)
            let shown = videos.matchingPlaylistSearch(query)
            PlaylistPanes(coverURL: playlist.coverURL) {
                header(playlist, videos: videos)
            } rows: { showsHeader, covered in
                // A Mac List ignores content margins, so each row keeps clear of the pane itself.
                let insets = covered > 0 ? EdgeInsets(top: 0, leading: covered + 16, bottom: 0, trailing: 16) : nil
                List {
                    if showsHeader { header(playlist, videos: videos).padding(.vertical, 8).listRowSeparator(.hidden) }
                    if playlist.videos.isEmpty {
                        emptyState.listRowInsets(insets)
                    } else if shown.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .listRowSeparator(.hidden)
                            .listRowInsets(insets)
                    }
                    ForEach(shown) { video in
                        row(video, playlist: playlist, videos: videos)
                    }
                    // Dragging only means something in your own order, with every video on screen.
                    .onMove(perform: list != .liked && order == .manual && query.isEmpty && !selecting ? { from, to in
                        var ids = videos.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        reorder(playlist, ids)
                    } : nil)
                    .listRowInsets(insets)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .safeAreaInset(edge: .bottom) {
                if selecting { selectionBar(playlist, shown: shown) }
            }
            .pageTitle(playlist.name)
            .playlistSearchAndSort(query: $query, order: $order, isLocal: true)
            .pageToolbar {
                if !playlist.videos.isEmpty {
                    ToolbarIconButton(selecting ? "Done selecting" : "Select videos",
                               systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle") {
                        selecting.toggle()
                        selected = []
                    }
                }
            }
            .onAppear {
                order = PlaylistOrder.stored(for: playlist.id)
                if list == .watchLater { library.sweepWatchLater() }
                library.fillInDetails(of: playlist.videos, likes: list == .liked)
            }
            .onChange(of: playlist.videos.count) {
                library.fillInDetails(of: playlist.videos, likes: list == .liked)
            }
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

    private var emptyState: some View {
        Group {
            switch list {
            case .playlist:
                ContentUnavailableView("Nothing here yet", systemImage: "list.and.film",
                                       description: Text("Add videos from the Save to Playlist menu on a video."))
            case .watchLater:
                ContentUnavailableView("No Saved Videos", systemImage: "clock",
                                       description: Text("Videos you save for later will appear here."))
            case .liked:
                ContentUnavailableView("No Liked Videos", systemImage: "hand.thumbsup",
                                       description: Text("Videos you like will appear here."))
            }
        }
        .listRowSeparator(.hidden)
    }

    private func header(_ playlist: UserPlaylist, videos: [Video]) -> some View {
        PlaylistHeader(title: playlist.name, details: "\(playlist.videos.count) videos",
                       about: playlist.description, coverURL: playlist.coverURL) {
            if !videos.isEmpty {
                PlayButtons {
                    play(videos, from: 0, title: playlist.name)
                } shuffle: {
                    play(videos, from: Int.random(in: videos.indices), title: playlist.name, shuffle: true)
                }
            }
            HStack(spacing: 10) {
                if !videos.isEmpty {
                    PlaylistDownloadButton(id: downloadId(playlist), title: playlist.name, videos: playlist.videos, iconOnly: true)
                    AddAllMenu(videos: videos)
                    let export = PlaylistExport(name: playlist.name, videos: playlist.videos)
                    ShareLink(item: export, preview: SharePreview(export.fileName)) {
                        Image(systemName: "square.and.arrow.up").roundIconLabel()
                    }
                    .roundGlass()
                    .tooltip("Share")
                    .clickable()
                }
                Menu {
                    Button("Export…") { PlaylistExport(name: playlist.name, videos: playlist.videos).save() }
                        .disabled(playlist.videos.isEmpty)
                    if isPlaylist {
                        if WatchVideosLink.url(playlist.videos.map(\.id)) != nil {
                            Button("Copy YouTube Link") { copyYouTubeLink(playlist) }
                        }
                        Button("Edit Playlist…") { editing = true }
                        Button("Change Cover…") { choosingCover = true }
                        Button("Delete Playlist", role: .destructive) { confirmingDelete = true }
                    }
                } label: {
                    Image(systemName: "ellipsis").roundIconLabel()
                }
                .roundGlass()
                .tooltip("More options")
                .clickable()
            }
        }
    }

    private func copyYouTubeLink(_ playlist: UserPlaylist) {
        let ids = playlist.videos.map(\.id)
        guard let link = WatchVideosLink.url(ids) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        library.announce(WatchVideosLink.youTubeIds(ids).count > WatchVideosLink.limit
            ? "Link copied. It holds the first \(WatchVideosLink.limit) videos" : "Link copied")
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
                PlaylistRow(video: video)
            }
        }
        .buttonStyle(.plain)
        .clickable()
        .listRowSeparator(.hidden)
        .contextMenu {
            VideoMenuItems(video: video) {
                if order == .manual && list != .liked {
                    Button("Move to Top", systemImage: "arrow.up.to.line") { move(video.id, toStart: true, in: playlist) }
                    Button("Move to Bottom", systemImage: "arrow.down.to.line") { move(video.id, toStart: false, in: playlist) }
                }
                Button(removeTitle, systemImage: "text.badge.minus", role: .destructive) {
                    remove([video.id], from: playlist)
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
                remove(selected, from: playlist)
                selected = []
                selecting = false
            }
            .disabled(selected.isEmpty)
            .clickable()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect()
        .padding(12)
    }

    private func move(_ videoId: String, toStart: Bool, in playlist: UserPlaylist) {
        var ids = playlist.videos.map(\.id).filter { $0 != videoId }
        ids.insert(videoId, at: toStart ? 0 : ids.count)
        reorder(playlist, ids)
    }

    private func reorder(_ playlist: UserPlaylist, _ ids: [String]) {
        if list == .watchLater {
            library.orderWatchLater(ids)
        } else {
            library.reorderPlaylist(playlist.id, videoIds: ids)
        }
    }

    private func play(_ videos: [Video], from index: Int, title: String, shuffle: Bool = false) {
        let start = playerController.queue.set(videos, startIndex: index, title: title, shuffle: shuffle)
        playerController.queue.source = list
        if let start { appState.open(start) }
    }
}
