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
                ContentUnavailableView("Search YouTube", systemImage: "magnifyingglass",
                                       description: Text("Type in the search field in the sidebar and press Return."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                SearchResultsBody(isListMode: isListMode) { submit($0) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .topBar {
                        SearchFilterBar(filter: search.filter) { search.apply($0, library: library) }
                    }
            }
        }
        .navigationTitle(search.query.isEmpty ? "Search" : search.query)
        .toolbar {
            ToolbarItem {
                Button(action: dictate) {
                    Label("Voice Search", systemImage: "mic")
                }
                .tooltip("Voice search: speak with macOS Dictation, then press Return")
            }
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

    /// Android opens the system's speech recogniser; on the Mac that is Dictation, typing into the
    /// search field.
    private func dictate() {
        appState.focusSearch()
        // The field has to be editing before Dictation has somewhere to type.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
        }
    }

    private func submit(_ text: String) {
        Task { await appState.submitSearch(text, library: library) }
    }
}
