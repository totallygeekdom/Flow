import SwiftUI
import FlowCore

// Placeholder screens. Each one becomes a real feature in later steps:
// Subscriptions in step 3, Search in step 2, Library in step 3.
// `ContentUnavailableView` is Apple's built-in "nothing here yet" layout.

struct SubscriptionsView: View {
    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
    @Environment(LibraryModel.self) private var library
    /// Like Android's "Hide watched" in the subscriptions feed.
    @AppStorage("hideWatchedSubscriptions") private var hideWatched = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayable = false

    var body: some View {
        Group {
            if library.data.subscriptions.isEmpty {
                ContentUnavailableView(
                    "No Subscriptions Yet",
                    systemImage: "play.square.stack",
                    description: Text("Open a video and click Subscribe next to the channel name.")
                )
            } else if library.subscriptionFeed.isEmpty && library.isLoadingSubscriptions {
                ProgressView("Loading your subscriptions…")
            } else {
                ScrollView {
                    // The two toggles are read here too so the grid refreshes when they change.
                    VideoGrid(videos: library.filteredSubscriptionFeed)
                        .id("\(hideWatched)\(hideUnplayable)")
                }
            }
        }
        .navigationTitle("Subscriptions")
        .toolbar {
            Toggle(isOn: $hideWatched) { Label("Hide Watched", systemImage: "eye.slash") }
                .help("Hide videos you've already watched")
            Button { Task { await library.refreshSubscriptions() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh (⌘R)")
            .disabled(library.isLoadingSubscriptions)
        }
        .task {
            guard !isSwipeUnderlay else { return }
            if library.subscriptionFeed.isEmpty { await library.refreshSubscriptions() }
        }
    }
}

struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @State private var deleting: UserPlaylist?
    @State private var confirmingClear = false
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
            Section("My Playlists") {
                if library.data.userPlaylists.isEmpty {
                    Text("Make a playlist from the ⋯ menu on a video, or here.").foregroundStyle(.secondary)
                }
                ForEach(library.data.userPlaylists) { playlist in
                    NavigationLink(value: playlist) {
                        Label {
                            Text(playlist.name)
                            Text("\(playlist.videos.count) videos").foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "music.note.list")
                        }
                        .clickable()
                    }
                    .contextMenu {
                        Button("Rename…") { library.nameRequest = PlaylistNameRequest(renaming: playlist) }
                        Button("Delete…", role: .destructive) { deleting = playlist }
                    }
                }
                Button("New Playlist…", systemImage: "plus") { library.nameRequest = PlaylistNameRequest() }
                    .buttonStyle(.link)
            }
            if !library.data.savedPlaylists.isEmpty {
                Section("Saved Playlists") {
                    ForEach(library.data.savedPlaylists) { playlist in
                        NavigationLink(value: playlist) {
                            Label(playlist.title, systemImage: "list.bullet.rectangle")
                                .clickable()
                        }
                    }
                }
            }
            if !downloads.items.isEmpty || !downloads.states.isEmpty {
                Section("Downloads") {
                    ForEach(downloads.activeIDs, id: \.self) { id in
                        HStack {
                            Text(downloads.videos[id]?.title ?? id).lineLimit(1)
                            Spacer()
                            switch downloads.states[id] {
                            case .downloading(let fraction)?:
                                ProgressView(value: fraction).frame(width: 120)
                            case .failed(let message)?:
                                Text(message).foregroundStyle(.red).lineLimit(1)
                            default:
                                ProgressView().controlSize(.small)
                            }
                            IconButton("Cancel", systemImage: "xmark.circle") { downloads.cancel(id) }
                                .buttonStyle(.plain)
                        }
                    }
                    ForEach(downloads.items) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.title).lineLimit(1)
                                Text(item.channelName).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                            }
                            .buttonStyle(.link)
                        }
                        .contextMenu {
                            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) }
                            Button("Delete File", role: .destructive) { downloads.remove(item) }
                        }
                    }
                }
            }
            videoSection("Watch Later", all: library.data.watchLater,
                         empty: filter.isEmpty ? "Click the clock on a video to save it for later." : "No matches.")
            videoSection("Liked Videos", all: library.data.liked,
                         empty: filter.isEmpty ? "Videos you like will appear here." : "No matches.")
            Section("History") {
                let history = library.data.history.filter { matches($0.video) }
                if history.isEmpty {
                    Text(filter.isEmpty ? "Videos you watch will appear here." : "No matches.").foregroundStyle(.secondary)
                }
                ForEach(history) { entry in
                    NavigationLink(value: entry.video) {
                        VideoRow(video: entry.video)
                            .overlay(alignment: .bottomLeading) {
                                if entry.progress > 0 {
                                    ProgressView(value: entry.progress)
                                        .tint(.red)
                                        .frame(width: 168)
                                        .controlSize(.mini)
                                }
                            }
                    }
                    .contextMenu {
                        QueueMenuItems(video: entry.video)
                        Button("Remove from History", systemImage: "trash") { library.removeFromHistory(entry.id) }
                    }
                }
            }
        }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { playlist in
            Button("Delete", role: .destructive) { library.deletePlaylist(playlist.id) }
        }
        .navigationTitle("Library")
        .searchable(text: $filter, prompt: "Search Watch Later, Liked and History")
        .toolbar {
            Button("Clear History", systemImage: "trash") { confirmingClear = true }
                .help("Clear History")
                .disabled(library.data.history.isEmpty)
        }
        .confirmationDialog("Clear your watch history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { library.clearHistory() }
        } message: {
            Text("Your recommendations keep what they've learned. To reset those too, use Settings.")
        }
    }

    /// Watch Later and Liked Videos play as playlists, like on Android: clicking a video queues
    /// the whole list, filtered or not, and starts there.
    private func videoSection(_ title: String, all: [Video], empty: String) -> some View {
        let videos = all.filter(matches)
        return Section(title) {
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
                    QueueMenuItems(video: video)
                    AddToPlaylistMenu(video: video)
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// Set on the copy of a page shown beneath a back swipe, which must not start loading anything.
    @Entry var isSwipeUnderlay = false
}
