import SwiftUI
import FlowCore

/// A channel's page as on Android: banner and header, the channel's own tabs and About, and each
/// tab's sort, watched filter, search and grid or list.
struct ChannelView: View {
    let channel: Channel

    @Environment(LibraryModel.self) private var library
    @State private var model = ChannelModel()
    /// Android's channel settings, with its defaults. Unset, the layout follows Home's.
    @AppStorage("channelWatchFilter") private var watchState = "ANY"
    @AppStorage("channelIsGridView") private var gridChoice: Bool?
    @AppStorage("homeViewMode") private var homeViewMode = "GRID"
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    /// How tall the banner and details are, and whether they've scrolled away above the tabs.
    @State private var headerHeight: CGFloat = 0
    @State private var isPinned = false
    /// How far the title bar reaches down, in a window or in full screen.
    @State private var titleBarHeight: CGFloat = 0

    private var isGrid: Bool { gridChoice ?? (homeViewMode != "LIST") }

    private var name: String {
        let loaded = model.screen?.header.channel.name ?? ""
        return loaded.isEmpty ? channel.name : loaded
    }

    private var watchedIds: [String] {
        library.data.history.filter { entry in
            entry.video.isShort == true
                ? entry.progress >= WatchRules.shortCompleteFraction
                : WatchRules.isWatched(fraction: entry.progress, duration: entry.video.duration)
        }.map(\.video.id)
    }

    var body: some View {
        ScrollView {
            if let screen = model.screen {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    VStack(alignment: .leading, spacing: 0) {
                        ChannelHeaderView(header: screen.header)
                        ChannelNoteCard(channel: screen.header.channel)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    Section {
                        content(screen)
                    } header: {
                        tabBar(screen)
                    }
                }
            } else if let message = model.errorMessage {
                LoadFailed(title: "Couldn't Load Channel", message: message) {
                    Task { await model.load(channel.id) }
                }
            } else {
                ProgressView().padding(40).frame(maxWidth: .infinity)
            }
        }
        .onScrollGeometryChange(for: Bool.self) { [headerHeight] geometry in
            headerHeight > 0 && geometry.contentOffset.y + geometry.contentInsets.top >= headerHeight - 0.5
        } action: { _, pinned in
            isPinned = pinned
        }
        // Once the tabs stick, their own blur covers the title bar too, so the system's steps aside.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(isPinned, for: .top)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, height in
            titleBarHeight = height
        }
        .navigationTitle(name)
        .toolbar {
            if let tab = model.tab, tab.kind != "Home", tab.kind != "Posts", tab.kind != "About" {
                IconButton(isGrid ? "List view" : "Grid view", systemImage: isGrid ? "list.bullet" : "square.grid.2x2") {
                    gridChoice = !isGrid
                }
            }
            if let link = URL(string: "https://www.youtube.com/channel/\(model.screen?.header.channel.id ?? channel.id)") {
                ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }
                    .tooltip("Share")
            }
        }
        .task { await model.load(channel.id) }
        // Clears the channel's new-upload mark in Subscriptions.
        .task { library.subscriptions.channelOpened(channel.id) }
        .task(id: "\(model.screen != nil) \(model.selectedTab)") {
            guard let tab = model.tab else { return }
            // Its own task: leaving the tab mustn't cancel a load whose state is already kept.
            Task { await model.ensureLoaded(tab, watchState: watchState, watched: watchedIds) }
        }
        .task(id: model.searchQuery) { await model.search() }
        .onChange(of: watchState) {
            Task { await model.watchStateChanged(watchState, watched: watchedIds) }
        }
    }

    private func tabBar(_ screen: ChannelScreenInfo) -> some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(Array(screen.tabs.enumerated()), id: \.offset) { index, tab in
                            FlowChip(tab.title, isSelected: model.selectedTab == index) { model.selectedTab = index }
                        }
                    }
                }
                .controlSize(.large)
                .padding(.vertical, 2)
            }
            .pageRow()
            if let tab = model.tab, tab.kind != "About" {
                let state = model.state(of: tab)
                if !state.filters.isEmpty || tab.hasWatchFilter {
                    ChannelFilterBar(
                        filters: state.filters,
                        selected: state.selected,
                        watchState: tab.hasWatchFilter ? watchState : nil,
                        showsSearch: tab.kind != "Shorts",
                        model: model,
                        onFilter: { group, option in
                            Task {
                                await model.select(tab, group: group, option: option,
                                                   watchState: watchState, watched: watchedIds)
                            }
                        },
                        onWatchState: { watchState = $0 }
                    )
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Only needed once the tabs stick to the top with videos passing under them. Drawn all
        // the time, it showed as a band in a different shade across the page.
        .background {
            if isPinned {
                TopBlur()
                    .padding(.top, -titleBarHeight)
                    .padding(.bottom, -TopBlur.fade)
            }
        }
    }

    @ViewBuilder
    private func content(_ screen: ChannelScreenInfo) -> some View {
        if let tab = model.tab {
            switch tab.kind {
            case "About":
                ChannelAboutView(header: screen.header)
            case "Posts":
                ChannelPostsList(channel: screen.header.channel)
            case "Videos" where isSearching:
                searchResults
            case "Home":
                loaded(tab) { state in
                    ChannelHomeShelves(shelves: state.shelves, shortsEnabled: shortsEnabled) { index in
                        model.selectedTab = index
                    }
                }
            default:
                loaded(tab) { tabItems(tab, state: $0) }
            }
        } else {
            ContentUnavailableView("This channel has nothing to show.", systemImage: "person.crop.rectangle")
        }
    }

    private var isSearching: Bool {
        model.searchActive && !model.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private func loaded<Shown: View>(_ tab: ChannelPageTab,
                                     @ViewBuilder show: (ChannelModel.TabState) -> Shown) -> some View {
        let state = model.state(of: tab)
        if let message = state.errorMessage {
            LoadFailed(title: "Couldn't Load \(tab.title)", message: message) {
                Task { await model.retry(tab, watchState: watchState, watched: watchedIds) }
            }
        } else if state.isLoading && state.items.isEmpty && state.shelves.isEmpty {
            ProgressView().padding(40).frame(maxWidth: .infinity)
        } else {
            show(state)
        }
    }

    /// A video finished since the list loaded leaves an Unwatched list without another request.
    private func visibleItems(_ tab: ChannelPageTab, state: ChannelModel.TabState) -> [PageItem] {
        var items = state.items
        if tab.hasWatchFilter && watchState != "ANY" {
            let watched = Set(watchedIds)
            items = items.filter { item in
                switch item {
                case .video(let video), .short(let video): watched.contains(video.id) == (watchState == "WATCHED")
                default: true
                }
            }
        }
        if !shortsEnabled && tab.kind != "Shorts" {
            items = items.filter { if case .short = $0 { false } else { true } }
        }
        // The Playlists tab searches what it has loaded.
        let query = model.searchQuery.trimmingCharacters(in: .whitespaces)
        if tab.kind == "Playlists" && model.searchActive && !query.isEmpty {
            items = items.filter { item in
                if case .playlist(let playlist) = item { playlist.title.localizedCaseInsensitiveContains(query) } else { false }
            }
        }
        return items
    }

    @ViewBuilder
    private func tabItems(_ tab: ChannelPageTab, state: ChannelModel.TabState) -> some View {
        let items = visibleItems(tab, state: state)
        if items.isEmpty && state.continuation == nil {
            if tab.kind == "Playlists" && model.searchActive && !model.searchQuery.isEmpty {
                empty("No results found for \"\(model.searchQuery)\"")
            } else if tab.hasWatchFilter && watchState != "ANY" {
                ContentUnavailableView {
                    Label(watchState == "UNWATCHED" ? "You've watched everything here" : "No watched videos here",
                          systemImage: "eye")
                } description: {
                    Text(watchState == "UNWATCHED" ? "New videos show up here until you watch them."
                                                   : "Videos you finish show up here.")
                } actions: {
                    Button("Show all") { watchState = "ANY" }.clickable()
                }
            } else {
                empty(tab.emptyText)
            }
        } else {
            ChannelItemsGrid(items: items, isGrid: isGrid, isShorts: tab.kind == "Shorts")
        }
        if let token = state.continuation {
            if state.nextPageFailed {
                Button("Couldn't load more. Try Again") { Task { await model.loadMore(tab) } }
                    .clickable()
                    .frame(maxWidth: .infinity).padding()
            } else {
                LoadMoreRow { await model.loadMore(tab) }.id(token)
            }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if model.isSearching {
            ProgressView().padding(40).frame(maxWidth: .infinity)
        } else if let message = model.searchError {
            LoadFailed(title: "Couldn't Search This Channel", message: message) {
                Task { await model.search() }
            }
        } else if model.searchVideos.isEmpty && model.searchPlaylists.isEmpty {
            empty("No results found for \"\(model.searchQuery)\"")
        } else {
            ChannelItemsGrid(
                items: model.searchVideos.map(PageItem.video) + model.searchPlaylists.map(PageItem.playlist),
                isGrid: isGrid, isShorts: false
            )
        }
    }

    private func empty(_ text: String) -> some View {
        ContentUnavailableView(text, systemImage: "rectangle.stack")
    }
}
