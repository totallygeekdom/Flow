import SwiftUI
import FlowCore

// Placeholder screens. Each one becomes a real feature in later steps:
// Home and Subscriptions in step 3, Search in step 2, Library in step 3.
// `ContentUnavailableView` is Apple's built-in "nothing here yet" layout.

struct HomeView: View {
    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Group {
            if library.homeFeed.isEmpty && library.isLoadingHome {
                ProgressView("Finding videos for you…")
            } else if library.homeFeed.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Here Yet", systemImage: "sparkles")
                } description: {
                    Text(library.lastError ?? "Search for something and watch a few videos, or subscribe to channels. FlowNeuro learns what you like, right here on your Mac.")
                } actions: {
                    Button("Refresh") { Task { await library.refreshHome() } }
                }
            } else {
                ScrollView {
                    let interests = library.topInterests()
                    if !interests.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(interests, id: \.self) { interest in
                                    Text(interest)
                                        .font(.callout)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(.quaternary, in: Capsule())
                                }
                            }
                            .padding(.horizontal)
                        }
                        .padding(.top)
                        .help("What FlowNeuro thinks you're into")
                    }
                    VideoGrid(videos: library.homeFeed, showsNotInterested: true)
                }
            }
        }
        .navigationTitle("Home")
        .toolbar {
            Button { Task { await library.refreshHome() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh (⌘R)")
            .disabled(library.isLoadingHome)
        }
        .task {
            // Not awaited: at launch the view is rebuilt right after it appears,
            // which cancels its task and would cancel every request in the load.
            guard !isSwipeUnderlay else { return }
            if library.homeFeed.isEmpty || library.homeIsStale { Task { await library.refreshHome() } }
        }
    }
}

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

struct SearchView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @State private var results = SearchResults()
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var lastQuery = ""
    /// Counts searches, so an older one that answers late can't replace newer results.
    @State private var searchNumber = 0
    @State private var suggestions: [String] = []
    /// The filter chosen from the toolbar menu; nil searches unfiltered.
    @State private var filterParams: String?
    /// The menu comes with the first page and stays while you page or refilter.
    @State private var filterGroups: [SearchFilterGroup] = []

    var body: some View {
        @Bindable var appState = appState

        Group {
            if isSearching {
                ProgressView("Searching…")
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Search Failed", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await search(lastQuery, keepingFilter: true) } }
                }
            } else if lastQuery.isEmpty {
                ContentUnavailableView(
                    "Search YouTube",
                    systemImage: "magnifyingglass",
                    description: Text("Type in the search field in the toolbar and press Return.")
                )
            } else if results.isEmpty {
                ContentUnavailableView.search(text: lastQuery)
            } else {
                SearchResultsView(results: results, loadMore: loadMore)
            }
        }
        .navigationTitle(lastQuery.isEmpty ? "Search" : lastQuery)
        .toolbar {
            if !filterGroups.isEmpty {
                ToolbarItem {
                    Menu {
                        ForEach(filterGroups, id: \.title) { group in
                            Section(group.title) {
                                ForEach(group.options, id: \.params) { option in
                                    Button {
                                        // Picking the chosen option again clears the filter.
                                        filterParams = option.isSelected || option.params.isEmpty ? nil : option.params
                                        Task { await search(lastQuery, keepingFilter: true) }
                                    } label: {
                                        if option.isSelected {
                                            Label(option.label, systemImage: "checkmark")
                                        } else {
                                            Text(option.label)
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                    }
                    .help("Filter by upload date, type, duration or sort order")
                }
            }
        }
        // Puts a native search field in the window's toolbar.
        .searchable(text: $appState.searchText, placement: .toolbar)
        // Suggestions drop down under the search field as you type.
        .searchSuggestions {
            ForEach(suggestions, id: \.self) { suggestion in
                Label(suggestion, systemImage: "magnifyingglass").searchCompletion(suggestion)
            }
        }
        .onSubmit(of: .search) {
            suggestions = []
            Task { await search(appState.searchText) }
        }
        // Waits for a pause in typing before asking, and cancels the
        // previous request when you type again.
        .task(id: appState.searchText) {
            let text = appState.searchText.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text != lastQuery else { suggestions = []; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let found = (try? await SharedEngine.suggestions(for: text)) ?? []
            // Picking a suggestion changes the text and searches at once; don't
            // reopen the list for a query that's already been searched.
            guard !Task.isCancelled, text != lastQuery else { return }
            suggestions = found
        }
    }

    private func loadMore() async {
        guard let token = results.continuation else { return }
        let number = searchNumber
        let more = try? await nextPage(token)
        guard number == searchNumber else { return }
        if let more { results.append(more) } else { results.continuation = nil }
    }

    private func nextPage(_ token: String) async throws -> SearchResults {
        try await SharedEngine.searchVideos(lastQuery, continuation: token, params: filterParams)
    }

    private func search(_ query: String, keepingFilter: Bool = false) async {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        if !keepingFilter {
            filterParams = nil
            filterGroups = []
        }
        lastQuery = query
        searchNumber += 1
        let number = searchNumber
        library.didSearch(query)
        isSearching = true
        errorMessage = nil
        defer { if number == searchNumber { isSearching = false } }
        do {
            let found = try await SharedEngine.searchVideos(query, params: filterParams)
            guard number == searchNumber else { return }
            results = found
            if !results.filterGroups.isEmpty { filterGroups = results.filterGroups }
        } catch {
            guard number == searchNumber else { return }
            errorMessage = error.localizedDescription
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
