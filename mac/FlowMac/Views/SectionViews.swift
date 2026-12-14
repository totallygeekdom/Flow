import SwiftUI
import FlowCore

// Placeholder screens. Each one becomes a real feature in later steps:
// Home and Subscriptions in step 3, Search in step 2, Library in step 3.
// `ContentUnavailableView` is Apple's built-in "nothing here yet" layout.

struct HomeView: View {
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
                    let interests = library.neuro.topInterests()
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
            .disabled(library.isLoadingHome)
        }
        .task {
            if library.homeFeed.isEmpty { await library.refreshHome() }
        }
    }
}

struct SubscriptionsView: View {
    @Environment(LibraryModel.self) private var library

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
                    VideoGrid(videos: library.subscriptionFeed)
                }
            }
        }
        .navigationTitle("Subscriptions")
        .toolbar {
            Button { Task { await library.refreshSubscriptions() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(library.isLoadingSubscriptions)
        }
        .task {
            if library.subscriptionFeed.isEmpty { await library.refreshSubscriptions() }
        }
    }
}

struct SearchView: View {
    @Environment(AppState.self) private var appState
    @State private var results: [Video] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var lastQuery = ""

    var body: some View {
        @Bindable var appState = appState

        Group {
            if isSearching {
                ProgressView("Searching…")
            } else if let errorMessage {
                ContentUnavailableView("Search Failed", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
            } else if lastQuery.isEmpty {
                ContentUnavailableView(
                    "Search YouTube",
                    systemImage: "magnifyingglass",
                    description: Text("Type in the search field in the toolbar and press Return.")
                )
            } else if results.isEmpty {
                ContentUnavailableView.search(text: lastQuery)
            } else {
                List(results) { video in
                    // Pushes VideoDetailView via ContentView's navigationDestination.
                    NavigationLink(value: video) {
                        VideoRow(video: video)
                    }
                }
            }
        }
        .navigationTitle(lastQuery.isEmpty ? "Search" : lastQuery)
        // Puts a native search field in the window's toolbar.
        .searchable(text: $appState.searchText, placement: .toolbar)
        .onSubmit(of: .search) {
            Task { await search(appState.searchText) }
        }
    }

    private func search(_ query: String) async {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        lastQuery = query
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        do {
            results = try await InnerTube.shared.search(query)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @State private var confirmingClear = false

    var body: some View {
        List {
            Section("Subscriptions") {
                if library.data.subscriptions.isEmpty {
                    Text("None yet").foregroundStyle(.secondary)
                }
                ForEach(library.data.subscriptions) { channel in
                    NavigationLink(value: channel) {
                        Label(channel.name, systemImage: "person.crop.circle")
                    }
                }
            }
            Section("History") {
                if library.data.history.isEmpty {
                    Text("Videos you watch will appear here.").foregroundStyle(.secondary)
                }
                ForEach(library.data.history.prefix(200)) { entry in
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
                }
            }
        }
        .navigationTitle("Library")
        .toolbar {
            Button("Clear History", systemImage: "trash") { confirmingClear = true }
                .disabled(library.data.history.isEmpty)
        }
        .confirmationDialog("Clear your watch history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { library.clearHistory() }
        } message: {
            Text("Your recommendations keep what they've learned. To reset those too, use Settings.")
        }
    }
}
