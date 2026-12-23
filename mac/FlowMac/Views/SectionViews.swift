import SwiftUI
import FlowCore

// Placeholder screens. Each one becomes a real feature in later steps:
// Subscriptions in step 3, Search in step 2, Library in step 3.
// `ContentUnavailableView` is Apple's built-in "nothing here yet" layout.

struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @AppStorage("notesEnabled") private var notesEnabled = true
    @State private var deleting: UserPlaylist?
    /// Android's sort order for the lists of playlists, newest first to start with.
    @AppStorage("playlistListOrder") private var listOrder = PlaylistListOrder.newest
    @State private var width: CGFloat = 0
    /// Filters Watch Later, Liked Videos and History by title or channel.
    @State private var filter = ""

    private func matches(_ video: Video) -> Bool {
        let words = filter.split(separator: " ")
        guard !words.isEmpty else { return true }
        let haystack = "\(video.title) \(video.channelName)"
        return words.allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
    }

    var body: some View {
        List {
            Section("Subscriptions") {
                if library.data.subscriptions.isEmpty {
                    Text("None yet").foregroundStyle(.secondary)
                }
                ForEach(library.data.subscriptions) { channel in
                    NavigationLink(value: channel) {
                        HStack {
                            ChannelAvatar(channel: channel, size: 24)
                            Text(channel.name)
                        }
                        .clickable()
                    }
                }
            }
            Section {
                if library.data.userPlaylists.isEmpty {
                    Text("Make a playlist from the ⋯ menu on a video, or here.").foregroundStyle(.secondary)
                }
                let ordered = listOrder.sorted(library.data.userPlaylists)
                ForEach(ordered) { playlist in
                    PlaylistLink(playlist: playlist)
                    .contextMenu {
                        Button("Rename…") { library.nameRequest = PlaylistNameRequest(renaming: playlist) }
                        Button("Delete…", role: .destructive) { deleting = playlist }
                    }
                }
                .onMove(perform: listOrder == .custom ? { from, to in
                    var ids = ordered.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    library.orderPlaylists(ids)
                } : nil)
                Button("New Playlist…", systemImage: "plus") { library.nameRequest = PlaylistNameRequest() }
                    .buttonStyle(.link)
            } header: {
                HStack {
                    Text("My Playlists")
                    Spacer()
                    Picker("Sort playlists", selection: $listOrder) {
                        ForEach(PlaylistListOrder.allCases) { Text(title(of: $0)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help(listOrder == .custom ? "Drag playlists to reorder them" : "Sort playlists")
                }
            }
            if !library.data.savedPlaylists.isEmpty {
                Section("Saved Playlists") {
                    let ordered = listOrder.sorted(library.data.savedPlaylists)
                    ForEach(ordered) { playlist in
                        NavigationLink(value: playlist) {
                            Label {
                                Text(playlist.title)
                            } icon: {
                                PlaylistThumbnail(url: playlist.thumbnailURL, symbol: "list.bullet.rectangle")
                            }
                            .clickable()
                        }
                    }
                    .onMove(perform: listOrder == .custom ? { from, to in
                        var ids = ordered.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        library.orderSavedPlaylists(ids)
                    } : nil)
                }
            }
            Section {
                NavigationLink(value: DownloadsPage()) {
                    Label {
                        Text("Downloads")
                        Text(downloads.jobs.isEmpty ? "\(downloads.items.count) videos"
                             : "\(downloads.items.count) videos, \(downloads.jobs.count) downloading")
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .clickable()
                }
            }
            videoSection("Watch Later", all: library.data.watchLater,
                         empty: filter.isEmpty ? "Click the clock on a video to save it for later." : "No matches.")
            videoSection("Liked Videos", all: library.data.liked,
                         empty: filter.isEmpty ? "Videos you like will appear here." : "No matches.")
            if notesEnabled {
                Section("Notes") {
                    NavigationLink(value: NotesPage()) {
                        Label {
                            Text("Notes")
                            Text("\(library.data.notes.count) notes").foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "note.text")
                        }
                        .clickable()
                    }
                }
            }
            Section {
                RecapEntryRow()
                NavigationLink(value: LocalMediaPage()) {
                    Label {
                        Text("Local media")
                        Text("Play videos on this Mac").foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "play.rectangle.on.rectangle")
                    }
                    .clickable()
                }
            }
            Section("History") {
                let history = library.data.history.filter { matches($0.video) }
                if history.isEmpty {
                    Text(filter.isEmpty ? "Videos you watch will appear here." : "No matches.").foregroundStyle(.secondary)
                }
                // The latest few; the History page has the rest, with its filters.
                ForEach(history.prefix(5)) { entry in
                    HistoryRow(entry: entry)
                }
                if !library.data.history.isEmpty {
                    NavigationLink(value: HistoryPage()) {
                        Label("Show all history", systemImage: "clock.arrow.circlepath").clickable()
                    }
                }
            }
        }
        // Android's tablet Library keeps its sections a readable width.
        .contentMargins(.horizontal, max(0, (width - 720) / 2), for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { playlist in
            Button("Delete", role: .destructive) { library.deletePlaylist(playlist.id) }
        }
        .navigationTitle("Library")
        .searchable(text: $filter, prompt: "Search Watch Later, Liked and History")
    }

    private func title(of order: PlaylistListOrder) -> String {
        switch order {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .name: "Name"
        case .custom: "Custom order"
        }
    }

    /// Watch Later and Liked Videos play as playlists, like on Android: clicking a video queues
    /// the whole list, filtered or not, and starts there.
    private func videoSection(_ title: String, all: [Video], empty: String) -> some View {
        let videos = all.filter(matches)
        return Section {
            if videos.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(videos) { video in
                Button {
                    let index = all.firstIndex { $0.id == video.id } ?? 0
                    if let start = playerController.queue.set(all, startIndex: index, title: title, shuffle: false) {
                        appState.path.append(start)
                    }
                } label: {
                    VideoRow(video: video)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    VideoMenuItems(video: video)
                }
            }
        } header: {
            HStack {
                Text(title)
                Spacer()
                if !all.isEmpty {
                    PlaylistDownloadButton(id: title, title: title, videos: all)
                        .buttonStyle(.link)
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// Set on the copy of a page shown beneath a back swipe, which must not start loading anything.
    @Entry var isSwipeUnderlay = false
}
