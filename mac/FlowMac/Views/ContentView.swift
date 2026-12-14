import SwiftUI
import FlowCore

/// The main window: a sidebar on the left and the selected section on the right.
///
/// `NavigationSplitView` gives us the standard Mac sidebar for free, including
/// the toggle button and the translucent sidebar material.
struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        // `@Bindable` lets us create two-way bindings ($...) into an @Observable object.
        @Bindable var appState = appState

        NavigationSplitView {
            List(SidebarItem.allCases, selection: $appState.selectedSection) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            switch appState.selectedSection {
            case .home: HomeView()
            case .subscriptions: SubscriptionsView()
            case .search: SearchView()
            case .library: LibraryView()
            case nil: Text("Select a section")
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(AppState())
}
