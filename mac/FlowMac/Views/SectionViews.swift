import SwiftUI
import FlowCore

// Placeholder screens. Each one becomes a real feature in later steps:
// Home and Subscriptions in step 3, Search in step 2, Library in step 3.
// `ContentUnavailableView` is Apple's built-in "nothing here yet" layout.

struct HomeView: View {
    var body: some View {
        ContentUnavailableView(
            "Recommendations",
            systemImage: "sparkles",
            description: Text("Your FlowNeuro recommendations will appear here.")
        )
        .navigationTitle("Home")
    }
}

struct SubscriptionsView: View {
    var body: some View {
        ContentUnavailableView(
            "No Subscriptions Yet",
            systemImage: "play.square.stack",
            description: Text("Videos from channels you subscribe to will appear here.")
        )
        .navigationTitle("Subscriptions")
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
    var body: some View {
        ContentUnavailableView(
            "Library",
            systemImage: "books.vertical",
            description: Text("Your history, playlists and liked videos will appear here.")
        )
        .navigationTitle("Library")
    }
}
