import SwiftUI
import FlowCore

/// What one channel page has loaded. Android's ChannelViewModel and ChannelTabController.
@MainActor @Observable
final class ChannelModel {
    struct TabState {
        var items: [PageItem] = []
        var shelves: [PageShelf] = []
        var continuation: String?
        var filters: [PageFilterGroup] = []
        /// The chosen option of each filter group, -1 for none.
        var selected: [Int] = []
        var isLoading = true
        var errorMessage: String?
        var nextPageFailed = false
        var params = ""
        var sortToken: String?
        var session: ChannelTabPages?
        /// Changes when the list starts over, so a late page can't land in the new one.
        var generation = UUID()
    }

    private(set) var screen: ChannelScreenInfo?
    private(set) var errorMessage: String?
    var selectedTab = 0
    private(set) var tabs: [String: TabState] = [:]

    var searchActive = false
    var searchQuery = ""
    private(set) var searchVideos: [Video] = []
    private(set) var searchPlaylists: [Playlist] = []
    private(set) var isSearching = false
    private(set) var searchError: String?

    var tab: ChannelPageTab? {
        guard let screen, screen.tabs.indices.contains(selectedTab) else { return nil }
        return screen.tabs[selectedTab]
    }

    func state(of tab: ChannelPageTab) -> TabState { tabs[tab.kind] ?? TabState() }

    private var showShorts: Bool {
        UserDefaults.standard.object(forKey: "shortsContentEnabled") as? Bool ?? true
    }

    func load(_ id: String) async {
        guard screen == nil else { return }
        errorMessage = nil
        do {
            let showTab = showShorts || UserDefaults.standard.bool(forKey: "channelShortsTabWhenHidden")
            let loaded = try await SharedEngine.channelScreen(id: id, showShorts: showTab)
            if UserDefaults.standard.bool(forKey: "channelOpensOnVideos") {
                selectedTab = loaded.tabs.firstIndex { $0.kind == "Videos" } ?? 0
            }
            screen = loaded
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    /// Loads a tab the first time it's shown, then keeps it.
    func ensureLoaded(_ tab: ChannelPageTab, watchState: String, watched: [String]) async {
        guard tabs[tab.kind] == nil, !tab.params.isEmpty, tab.kind != "Posts" else { return }
        if tab.kind == "Home" {
            await loadShelves(tab)
        } else {
            await start(tab, params: tab.params, sortToken: nil, selected: [], watchState: watchState, watched: watched)
        }
    }

    func retry(_ tab: ChannelPageTab, watchState: String, watched: [String]) async {
        tabs[tab.kind] = nil
        await ensureLoaded(tab, watchState: watchState, watched: watched)
    }

    private func loadShelves(_ tab: ChannelPageTab) async {
        guard let screen else { return }
        tabs[tab.kind] = TabState()
        var state = TabState()
        do {
            state.shelves = try await SharedEngine.channelShelves(screen.header, tab: tab, tabs: screen.tabs,
                                                                  showShorts: showShorts)
        } catch {
            state.errorMessage = error.localizedDescription
        }
        state.isLoading = false
        tabs[tab.kind] = state
    }

    private func start(_ tab: ChannelPageTab, params: String, sortToken: String?, selected: [Int],
                       watchState: String, watched: [String]) async {
        guard let screen else { return }
        var state = TabState()
        state.filters = tabs[tab.kind]?.filters ?? []
        state.selected = selected
        state.params = params
        state.sortToken = sortToken
        state.session = SharedEngine.channelTabSession(
            screen.header, tab: tab, params: params, sortToken: sortToken,
            watchState: tab.hasWatchFilter ? watchState : "ANY", watchedIds: watched
        )
        tabs[tab.kind] = state
        await loadPage(tab, token: nil, generation: state.generation)
    }

    func loadMore(_ tab: ChannelPageTab) async {
        guard let state = tabs[tab.kind], let token = state.continuation, !state.isLoading else { return }
        tabs[tab.kind]?.isLoading = true
        tabs[tab.kind]?.nextPageFailed = false
        await loadPage(tab, token: token, generation: state.generation)
    }

    private func loadPage(_ tab: ChannelPageTab, token: String?, generation: UUID) async {
        guard let session = tabs[tab.kind]?.session else { return }
        do {
            let page = try await session.page(token)
            guard var state = tabs[tab.kind], state.generation == generation else { return }
            let known = Set(state.items.map(\.id))
            state.items += page.items.filter { !known.contains($0.id) }
            state.continuation = page.continuation
            if !page.filters.isEmpty {
                state.filters = page.filters
                if state.selected.count != page.filters.count {
                    state.selected = page.filters.map { $0.options.firstIndex(where: \.isSelected) ?? -1 }
                }
            }
            state.isLoading = false
            tabs[tab.kind] = state
        } catch {
            guard var state = tabs[tab.kind], state.generation == generation else { return }
            state.isLoading = false
            if token == nil { state.errorMessage = error.localizedDescription } else { state.nextPageFailed = true }
            tabs[tab.kind] = state
        }
    }

    /// Choosing the option already in effect clears it, the only way back to the tab's default.
    func select(_ tab: ChannelPageTab, group: Int, option: Int, watchState: String, watched: [String]) async {
        guard let state = tabs[tab.kind], state.filters.indices.contains(group),
              state.filters[group].options.indices.contains(option) else { return }
        let clearing = state.selected.indices.contains(group) && state.selected[group] == option
        let selected = state.filters.indices.map { $0 == group && !clearing ? option : -1 }
        if clearing {
            await start(tab, params: tab.params, sortToken: nil, selected: selected,
                        watchState: watchState, watched: watched)
        } else {
            let chosen = state.filters[group].options[option]
            await start(tab, params: chosen.params.isEmpty ? tab.params : chosen.params,
                        sortToken: chosen.token.isEmpty ? nil : chosen.token, selected: selected,
                        watchState: watchState, watched: watched)
        }
    }

    /// Rebuilds the video tabs already open, each with the sort it had.
    func watchStateChanged(_ watchState: String, watched: [String]) async {
        for tab in screen?.tabs ?? [] where tab.hasWatchFilter {
            guard let state = tabs[tab.kind] else { continue }
            await start(tab, params: state.params, sortToken: state.sortToken, selected: state.selected,
                        watchState: watchState, watched: watched)
        }
    }

    func closeSearch() {
        searchActive = false
        searchQuery = ""
        searchVideos = []
        searchPlaylists = []
    }

    /// Call from a task keyed on the query, which cancels the one before it.
    func search() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchError = nil
        guard let screen, !query.isEmpty else {
            searchVideos = []
            searchPlaylists = []
            isSearching = false
            return
        }
        isSearching = true
        do {
            try await Task.sleep(for: .milliseconds(400))
            let found = try await SharedEngine.channelSearch(screen.header, query: query)
            try Task.checkCancellation()
            searchVideos = found.videos
            searchPlaylists = found.playlists
        } catch {
            if Task.isCancelled { return }
            searchError = error.localizedDescription
        }
        isSearching = false
    }
}
