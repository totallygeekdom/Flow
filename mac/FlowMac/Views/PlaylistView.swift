import SwiftUI
import FlowCore

/// A playlist's page: its title and owner, then its videos in order.
struct PlaylistView: View {
    let playlist: Playlist

    @State private var loaded: Playlist?
    @State private var videos: [Video] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var continuation: String?
    /// Set when the next page failed; the end of the list then offers to try again.
    @State private var nextPageFailed = false
    /// Goes up with each Try Again.
    @State private var attempt = 0
    @State private var query = ""
    @State private var order = PlaylistOrder.manual
    @State private var isLoadingMore = false
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState

    private var shown: Playlist { loaded ?? playlist }

    /// The videos in the chosen order; the search only narrows what is shown.
    private var ordered: [Video] { order.sorted(videos) }

    var body: some View {
        PlaylistPanes {
            header
        } rows: { showsHeader in
            // A ScrollView with a lazy stack, like the channel page, rather than a List: the
            // load-more row's task didn't fire dependably as the last row of a Mac List.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if showsHeader { header.padding([.horizontal, .bottom]) }
                    content
                }
                .padding(.vertical)
            }
        }
        .navigationTitle(shown.title)
        .onAppear { order = PlaylistOrder.stored(for: playlist.id) }
        .onChange(of: order) { order.store(for: playlist.id) }
        // A sort or a search needs the whole list, as on Android.
        .task(id: "\(order.rawValue) \(!query.isEmpty) \(isLoading)") {
            if order != .manual || !query.isEmpty { await loadAll() }
        }
        .task(id: "\(playlist.id) \(attempt)") {
            // Coming back to the page keeps what was loaded, including later pages.
            guard videos.isEmpty else { return }
            errorMessage = nil
            isLoading = true
            do {
                let page = try await SharedEngine.playlist(id: playlist.id)
                var details = page.playlist
                details.thumbnailURL = details.thumbnailURL ?? playlist.thumbnailURL
                loaded = details
                videos = page.videos
                continuation = page.continuation
            } catch {
                if Task.isCancelled { return }
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private var header: some View {
        let count = videos.isEmpty ? nil : "\(max(shown.videoCount ?? 0, videos.count)) videos"
        let details = [shown.channelName, count].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return PlaylistHeader(title: shown.title, details: details,
                              coverURL: shown.thumbnailURL ?? videos.first?.thumbnailURL) {
            if !videos.isEmpty {
                HStack {
                    Button("Play All", systemImage: "play.fill") { play(from: 0) }
                        .buttonStyle(.borderedProminent)
                        .clickable()
                    Button("Shuffle", systemImage: "shuffle") {
                        play(from: Int.random(in: videos.indices), shuffle: true)
                    }
                    .clickable()
                }
            }
            HStack(spacing: 10) {
                Button {
                    library.toggleSaved(shown)
                } label: {
                    Image(systemName: library.isSaved(shown) ? "bookmark.fill" : "bookmark")
                }
                .tooltip(library.isSaved(shown) ? "Remove from Library" : "Save to Library")
                .clickable()
                if !videos.isEmpty {
                    PlaylistDownloadButton(id: playlist.id, title: shown.title, videos: videos, allVideos: {
                        await loadAll()
                        return videos
                    }, iconOnly: true)
                    AddAllMenu(videos: videos)
                }
                if let link = URL(string: "https://www.youtube.com/playlist?list=\(playlist.id)") {
                    ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }
                        .tooltip("Share")
                        .clickable()
                }
                if !videos.isEmpty {
                    IconButton("Export playlist", systemImage: "square.and.arrow.down.on.square") {
                        Task {
                            await loadAll()
                            PlaylistExport(name: shown.title, videos: videos).save()
                        }
                    }
                    .clickable()
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if let errorMessage {
            LoadFailed(title: "Couldn't Load Playlist", message: errorMessage) { attempt += 1 }
        } else {
            PlaylistListControls(query: $query, order: $order, isLocal: false)
                .padding([.horizontal, .bottom])
            let all = ordered
            let found = all.matchingPlaylistSearch(query)
            if (order != .manual || !query.isEmpty) && continuation != nil && !nextPageFailed {
                ProgressView("Loading all videos…").frame(maxWidth: .infinity).padding()
            } else if found.isEmpty && !query.isEmpty {
                Text("No results found for \"\(query)\"").foregroundStyle(.secondary).padding()
            }
            ForEach(found) { video in
                let index = all.firstIndex { $0.id == video.id } ?? 0
                Button { play(from: index) } label: {
                    PlaylistRow(number: index + 1, video: video)
                }
                .buttonStyle(.plain)
                .clickable()
                .contextMenu {
                    QueueMenuItems(video: video)
                    AddToPlaylistMenu(video: video)
                }
                .padding(.horizontal)
            }
            if let token = continuation {
                if nextPageFailed {
                    Button("Couldn't load more. Try Again") {
                        nextPageFailed = false
                        if order != .manual || !query.isEmpty { Task { await loadAll() } }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else if order == .manual && query.isEmpty {
                    // `.id` gives each page's spinner a fresh task, as in search and channels.
                    LoadMoreRow { await loadMore(token) }.id(token)
                }
            }
        }
    }

    /// The playlist becomes the queue in the order on screen. In its own order, the queue keeps
    /// loading the later pages as it plays.
    private func play(from index: Int, shuffle: Bool = false) {
        let id = playlist.id
        let start = playerController.queue.set(
            ordered, startIndex: index, title: shown.title, shuffle: shuffle,
            continuation: order == .manual ? continuation : nil
        ) { token in
            let page = try await SharedEngine.playlist(id: id, continuation: token)
            return (page.videos, page.continuation)
        }
        if let start { appState.path.append(start) }
    }

    private func loadAll() async {
        while let token = continuation, !nextPageFailed, !Task.isCancelled {
            if isLoadingMore {
                try? await Task.sleep(for: .milliseconds(200))
            } else {
                await loadMore(token)
            }
        }
    }

    private func loadMore(_ token: String) async {
        guard !isLoadingMore, token == continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let page: PlaylistPage
        do {
            page = try await SharedEngine.playlist(id: playlist.id, continuation: token)
        } catch is CancellationError {
            return // Scrolled away; the row asks again when it reappears.
        } catch {
            if Task.isCancelled { return }
            print("Playlist \(playlist.id): next page failed: \(error)")
            nextPageFailed = true // Keep the token so Try Again can ask for the same page.
            return
        }
        let known = Set(videos.map(\.id))
        videos += page.videos.filter { !known.contains($0.id) }
        continuation = page.continuation
    }
}

/// Shown at the end of a list that has more pages. When it scrolls into
/// view it loads the next page, so lists grow as you scroll.
struct LoadMoreRow: View {
    let load: () async -> Void

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .padding()
            .task { await load() }
    }
}
