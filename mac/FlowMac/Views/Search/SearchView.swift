import AppKit
import SwiftUI
import FlowCore

/// Search results with the filter chips over them, like Android's search screen on a tablet. The
/// field, recent searches and suggestions are in the sidebar (`SidebarSearchField`).
struct SearchView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @State private var showingFilters = false
    /// Android's stored value means "list" despite its name. Unset, the layout follows Home's.
    @AppStorage("searchIsGridMode") private var listChoice: Bool?
    @AppStorage("homeViewMode") private var homeViewMode = "GRID"
    private var isListMode: Bool { listChoice ?? (homeViewMode == "LIST") }

    private var search: SearchModel { appState.search }

    var body: some View {
        Group {
            if search.query.isEmpty {
                ContentUnavailableView(search.filter.type == .shorts ? "Search Shorts" : "Search YouTube",
                                       systemImage: "magnifyingglass",
                                       description: Text("Type in the search field in the sidebar and press Return."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // A search already narrowed (from Shorts) says so, and can be changed.
                    .topBar {
                        if search.filter.type == .shorts {
                            SearchFilterBar(filter: search.filter) { search.apply($0, library: library) }
                        }
                    }
            } else {
                SearchResultsBody(isListMode: isListMode) { submit($0) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .topBar {
                        SearchFilterBar(filter: search.filter) { search.apply($0, library: library) }
                    }
            }
        }
        .pageTitle(search.query.isEmpty ? "Search" : search.query)
        .pageToolbar {
            if !search.query.isEmpty {
                ToolbarItemGroup {
                    Button {
                        showingFilters = true
                    } label: {
                        Label("Filters", systemImage: search.filter.activeCount > 0
                            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .tooltip(search.filter.activeCount > 0 ? "Filters (\(search.filter.activeCount) on)" : "Filters")
                    .popover(isPresented: $showingFilters, arrowEdge: .bottom) {
                        SearchFilterForm(filter: search.filter) { new in
                            showingFilters = false
                            if let new { search.apply(new, library: library) }
                        }
                    }
                    Button {
                        listChoice = !isListMode
                    } label: {
                        Label("Layout", systemImage: isListMode ? "square.grid.2x2" : "list.bullet")
                    }
                    .tooltip(isListMode ? "Show as a grid" : "Show as a list")
                }
            }
        }
        .onChange(of: appState.pendingSearch, initial: true) {
            guard let query = appState.pendingSearch else { return }
            appState.pendingSearch = nil
            submit(query)
        }
    }

    private func submit(_ text: String) {
        Task { await appState.submitSearch(text, library: library) }
    }
}
