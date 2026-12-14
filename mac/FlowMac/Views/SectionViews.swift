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

    var body: some View {
        @Bindable var appState = appState

        Group {
            if appState.searchText.isEmpty {
                ContentUnavailableView(
                    "Search YouTube",
                    systemImage: "magnifyingglass",
                    description: Text("Type in the search field in the toolbar.")
                )
            } else {
                ContentUnavailableView.search(text: appState.searchText)
            }
        }
        .navigationTitle("Search")
        // Puts a native search field in the window's toolbar.
        .searchable(text: $appState.searchText, placement: .toolbar)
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
