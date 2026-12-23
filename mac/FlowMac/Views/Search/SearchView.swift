import AppKit
import SwiftUI
import FlowCore

/// Search: your recent searches and YouTube's suggestions while you type, then the filter chips over
/// the results, like Android's search screen on a tablet.
struct SearchView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @State private var suggestions: [SearchSuggestionRow] = []
    @State private var showingFilters = false
    /// Android's stored value means "list" despite its name. Unset, the layout follows Home's.
    @AppStorage("searchIsGridMode") private var listChoice: Bool?
    @AppStorage("homeViewMode") private var homeViewMode = "GRID"
    private var isListMode: Bool { listChoice ?? (homeViewMode == "LIST") }
    @AppStorage("searchSuggestionsEnabled") private var suggestionsEnabled = true

    private var search: SearchModel { appState.search }
    private var typed: String { appState.searchText.trimmingCharacters(in: .whitespaces) }
    /// Editing the field brings the suggestions back over a finished search.
    private var isTyping: Bool { search.query.isEmpty || typed != search.query }

    var body: some View {
        @Bindable var appState = appState

        Group {
            if isTyping {
                SearchSuggestionsPanel(
                    typed: typed,
                    suggestions: suggestions,
                    submit: { submit($0) },
                    pick: { entry in
                        appState.searchText = entry.query
                        submit(entry.query, filter: entry.filter)
                    },
                    fill: { appState.searchText = $0 }
                )
            } else {
                SearchResultsBody(isListMode: isListMode) { submit($0) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaBar(edge: .top) {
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
            if !isTyping {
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
        .searchable(text: $appState.searchText, placement: .toolbar)
        .onSubmit(of: .search) { submit(appState.searchText) }
        .onChange(of: appState.pendingSearch, initial: true) {
            guard let query = appState.pendingSearch else { return }
            appState.pendingSearch = nil
            submit(query)
        }
        // Waits for a pause in typing, and drops the request for text you've since changed.
        .task(id: typed) {
            guard suggestionsEnabled, typed.count >= 2, typed != search.query else {
                suggestions = []
                return
            }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            let found = await SharedEngine.searchSuggestions(for: typed)
            if !Task.isCancelled, let found { suggestions = found }
        }
        .alert(search.notice ?? "", isPresented: Binding(get: { search.notice != nil }, set: { if !$0 { search.notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Android opens the system's speech recogniser; on the Mac that is Dictation, typing into the
    /// search field.
    private func dictate() {
        let field = NSApp.keyWindow?.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first
        field?.beginSearchInteraction()
        // The field has to be editing before Dictation has somewhere to type.
        DispatchQueue.main.async { NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) }
    }

    /// Runs typed text as a search, or opens it when it's a YouTube link.
    private func submit(_ raw: String, filter: QueryFilter? = nil) {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        Task {
            switch await SharedEngine.submission(text) {
            case .search(let query):
                suggestions = []
                appState.searchText = query
                search.submit(query, filter: filter, library: library)
            case .video(let id, let isShort):
                var video = (try? await SharedEngine.player(videoId: id))?.video ?? Video(id: id, title: "", channelName: "")
                video.isShort = isShort
                if isShort {
                    appState.path.append(ShortsSelection(shorts: [video], index: 0))
                } else {
                    appState.path.append(video)
                }
            case .playlist(let id):
                appState.path.append(Playlist(id: id, title: "Playlist"))
            case .channel(let id):
                appState.path.append(Channel(id: id, name: ""))
            case .unsupported:
                search.notice = "Flow can't open this kind of link"
            }
        }
    }
}
