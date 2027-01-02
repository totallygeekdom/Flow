import SwiftUI
import FlowCore

/// Home, laid out like Android's on a tablet: a grid of up to three columns, with the Continue
/// Watching and Shorts rows after the first full row.
struct HomeView: View {
    @Environment(\.isPageHidden) private var isPageHidden
    @AppStorage("deepFlowActive") private var deepFlow = false
    @Environment(LibraryModel.self) private var library
    @AppStorage("homeSubscriptionsEnabled") private var subscriptionsOnHome = true
    @AppStorage("homeShortsShelfEnabled") private var shortsShelf = true
    @AppStorage("hideWatchedVideosFromHome") private var hideWatched = false
    @AppStorage("watchedThreshold") private var watchedThreshold = "ALMOST_FINISHED"
    @AppStorage("continueWatchingEnabled") private var continueWatching = true
    @AppStorage("hideWatchedShorts") private var hideWatchedShorts = true
    @AppStorage("homeNewVideosButtonEnabled") private var newVideosButton = true
    @AppStorage("homeChipsEnabled") private var chipsEnabled = true
    @AppStorage("homeFeedEnabled") private var feedEnabled = true
    @AppStorage("homeViewMode") private var viewMode = "GRID"
    @State private var showsRefreshFailed = false
    @State private var network = OnlineMonitor()
    @State private var preview = HomePreviewModel()
    @State private var pageID = UUID()
    /// Where the cards are, and which have been on screen. Neither is observed, so that
    /// scrolling doesn't redraw Home.
    @State private var cardFrames = CardFrames()
    @State private var seenTimer = SeenTimer()
    @State private var viewportHeight: CGFloat = 0
    @AppStorage("feedAutoplay") private var feedAutoplay = "OFF"
    @Environment(PlayerController.self) private var playerController
    @Environment(\.controlActiveState) private var windowState
    @State private var isAtTop = true
    @State private var chipScrollToTop = 0
    @AppStorage("refreshHomeOnReselect") private var refreshOnReselect = true
    @Environment(AppState.self) private var appState

    private var isList: Bool { viewMode == "LIST" }

    /// Android's "Cards per row", set under Settings > Appearance.
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue

    private var home: HomeModel { library.home }
    private var state: HomeSnapshot { home.snapshot }

    private var onAll: Bool { state.selectedChip == "all" }

    var body: some View {
        Group {
            if !feedEnabled {
                ContentUnavailableView("Home Feed Disabled", systemImage: "house.slash",
                                       description: Text("Personalized recommendations are turned off. You can turn them on again in Settings > Feeds & content."))
            } else if onAll {
                content
            } else {
                chipContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A safe-area bar lets the feed scroll underneath, with the system's soft edge.
        .topBar {
            if feedEnabled && state.chips.count > 1 {
                HomeChipRow(chips: state.chips, selected: state.selectedChip) { home.selectChip($0) }
            }
        }
        .pageTitle("Home")
        .pageToolbar {
            if deepFlow {
                Button { DeepFlow.setActive(false) } label: {
                    Label("Deep Flow", systemImage: "eye.slash.fill")
                }
                .hoverHelp("Deep Flow is on: nothing is learned. Click to turn it off")
            }
            Button { refresh() } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .hoverHelp("Refresh (⌘R)")
            .disabled(!feedEnabled || (onAll ? state.isLoading || state.isRefreshing : state.isRefreshingChip))
        }
        .onAppear {
            home.pageShown(pageID)
            guard feedEnabled else { return }
            library.showHome()
        }
        .onDisappear {
            preview.release()
            home.pageGone(pageID)
        }
        .onChange(of: library.subscriptionFeed) { library.updateHome() }
        .onChange(of: [subscriptionsOnHome, shortsShelf, hideWatched, continueWatching, hideWatchedShorts, chipsEnabled]) {
            library.updateHome()
        }
        .onChange(of: watchedThreshold) { library.updateHome() }
        .environment(preview)
        .onChange(of: previewsAllowed) { updatePreview() }
        // Cards already on screen stay put when the connection returns; an empty page tries again.
        .onChange(of: network.isOnline) {
            if network.isOnline && state.cards.isEmpty && feedEnabled { home.refresh() }
        }
        .onChange(of: feedEnabled) {
            if feedEnabled { library.showHome() } else { home.hide() }
        }
        .onChange(of: state.refreshFailures) { old, new in
            if new > old { showsRefreshFailed = true }
        }
        .task(id: showsRefreshFailed) {
            guard showsRefreshFailed else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            showsRefreshFailed = false
        }
        .overlay(alignment: .bottom) {
            if showsRefreshFailed {
                HStack(spacing: 12) {
                    Text("Couldn't refresh your feed")
                    Button("Retry") {
                        showsRefreshFailed = false
                        home.refresh()
                    }
                    .capsuleButton()
                }
                .padding(12)
                .glassEffect()
                .padding()
            }
        }
    }

    /// Refresh on a chip reloads that chip alone.
    private func refresh() {
        if onAll { home.refresh() } else { home.refreshChip() }
    }

    /// The grid's columns for `width`, following "Cards per row".
    private func grid(for width: CGFloat) -> [GridItem] {
        if isList { return [GridItem(.flexible(), spacing: 16, alignment: .top)] }
        let preference = FeedColumns(rawValue: feedColumns) ?? .auto
        // A single card stays the size an automatic column would be.
        let widest: CGFloat = preference == .one ? width / CGFloat(FeedColumns.auto.count(width: width)) : .infinity
        return Array(repeating: GridItem(.flexible(maximum: widest), spacing: 16, alignment: .top),
                     count: preference.count(width: width))
    }

    private func position(of chip: String) -> Binding<String?> {
        let home = home
        return Binding(get: { home.scrollPositions[chip] }, set: { home.scrollPositions[chip] = $0 })
    }

    @ViewBuilder
    private var chipContent: some View {
        switch state.chipStatus {
        case .all, .loading:
            ProgressView()
        case .empty:
            ContentUnavailableView("Nothing Here Right Now", systemImage: "play.rectangle.on.rectangle",
                                   description: Text("Refresh to look again later."))
        case .failed:
            ContentUnavailableView {
                Label("Couldn't Load This Right Now", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Retry") { home.refreshChip() }.emptyStateButton()
            }
        case .videos, .mixes:
            GeometryReader { window in
                ScrollView {
                    LazyVGrid(columns: grid(for: max(window.size.width - 32, 0)), spacing: 20) {
                        if state.chipStatus == .mixes {
                            ForEach(state.mixes) { MixCard(mix: $0) }
                        } else {
                            ForEach(state.chipVideos) { video in
                                VideoGridCell(video: video, asRow: isList)
                                    .onAppear { home.chipCardShown(video.id) }
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(16)
                }
                .scrollPosition(id: position(of: state.selectedChip))
                // Each chip has its own list, left where you last had it.
                .id("\(state.selectedChip) \(chipScrollToTop)")
                .onChange(of: appState.homeReselects) {
                    let first = state.chipStatus == .mixes ? state.mixes.first?.id : state.chipVideos.first?.id
                    if let current = home.scrollPositions[state.selectedChip], current != first {
                        home.scrollPositions[state.selectedChip] = first
                        chipScrollToTop += 1
                    } else if refreshOnReselect {
                        home.refreshChip()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if state.cards.isEmpty && (state.isLoading || state.version == 0) {
            ProgressView("Finding videos for you…")
        } else if state.cards.isEmpty && (state.error != nil || !network.isOnline) {
            HomeOfflineView(message: state.error ?? "No internet connection.") { home.refresh() }
        } else if state.cards.isEmpty {
            ContentUnavailableView {
                Label("Nothing Here Yet", systemImage: "sparkles")
            } description: {
                Text("Search for something and watch a few videos, or subscribe to channels. FlowNeuro learns what you like, right here on your Mac.")
            } actions: {
                Button("Refresh") { home.refresh() }.emptyStateButton()
            }
        } else {
            feed
        }
    }

    private var feed: some View {
        GeometryReader { window in
            let width = max(window.size.width - 32, 0)
            let grid = grid(for: width)
            let columns = grid.count
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 20) {
                        Color.clear.frame(height: 0).id("top")
                        LazyVGrid(columns: grid, spacing: 20) {
                            ForEach(state.cards.prefix(columns)) { card($0) }
                        }
                        .scrollTargetLayout()
                        if !state.continueWatchingIds.isEmpty {
                            // Smaller than a feed card, so the row reads as a shelf of its own.
                            ContinueWatchingRow(ids: state.continueWatchingIds, cardWidth: min(max(width / 5, 230), 290))
                        }
                        if shortsShelf && !state.shorts.isEmpty {
                            HomeShortsRow(shorts: state.shorts)
                        }
                        LazyVGrid(columns: grid, spacing: 20) {
                            ForEach(state.cards.dropFirst(columns)) { card($0) }
                        }
                        .scrollTargetLayout()
                        footer
                    }
                    .padding(16)
                }
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 1 }
                    action: { _, atTop in isAtTop = atTop }
                .coordinateSpace(name: "home")
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
                .onPreferenceChange(PreviewFrames.self) {
                    cardFrames.all = $0
                    updatePreview()
                }
                // One watcher for the whole feed; one on every card made scrolling stutter.
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { ids in
                    seenTimer.visible(ids) { home.cardSeen($0) }
                }
                .onDisappear { seenTimer.visible([]) { _ in } }
                .scrollPosition(id: position(of: "all"))
                // Android: choosing Home again scrolls up; already at the top, it refreshes.
                .onChange(of: appState.homeReselects) {
                    if !isAtTop {
                        withAnimation { scroll.scrollTo("top", anchor: .top) }
                    } else if refreshOnReselect {
                        home.refresh()
                    }
                }
                .overlay(alignment: .top) {
                    if state.hasNewVideos && newVideosButton {
                        Button {
                            home.showNewVideos()
                            scroll.scrollTo("top", anchor: .top)
                        } label: {
                            Label("New videos", systemImage: "arrow.up")
                        }
                        .buttonStyle(.glassProminent)
                        .padding(.top, 8)
                    }
                }
            }
        }
    }

    /// No preview behind the main player, in another window's shadow or in the list layout.
    private var previewsAllowed: Bool {
        feedAutoplay != "OFF" && feedEnabled && onAll && !isList && appState.openedVideo == nil && !isPageHidden
            && windowState != .inactive && !playerController.isPlaying
    }

    private func updatePreview() {
        preview.layout(cardFrames.all, height: viewportHeight, allowed: previewsAllowed)
    }

    private func card(_ card: HomeSnapshot.Card) -> some View {
        VideoGridCell(video: card.video,
                      reason: card.fromChannelMemory ? "From a channel you watch" : nil, asRow: isList)
            .hoverHelp(card.why)
            .background {
                if feedAutoplay != "OFF", Self.canPreview(card.video) {
                    GeometryReader { geometry in
                        Color.clear.preference(key: PreviewFrames.self, value: [card.id: geometry.frame(in: .named("home"))])
                    }
                }
            }
            .onAppear { home.cardAppeared(card.id) }
    }

    private static func canPreview(_ video: Video) -> Bool {
        !video.isShort && (video.duration ?? 0) > 0
    }

    @ViewBuilder
    private var footer: some View {
        if state.isLoadingMore {
            ProgressView().controlSize(.small).padding()
        } else if state.loadMoreFailed {
            VStack(spacing: 8) {
                Text("Couldn't load more videos").font(.headline)
                Text("Check your connection").foregroundStyle(.secondary)
                Button("Retry") { home.retryLoadMore() }
                    .capsuleButton()
            }
            .padding()
        } else if !state.hasMorePages {
            VStack(spacing: 8) {
                Image(systemName: "sparkles").font(.title)
                Text("Personalized feed").font(.headline)
                Text("\(state.cards.count) videos curated for you").foregroundStyle(.secondary)
                Button { home.refresh() } label: { Label("Refresh feed", systemImage: "arrow.clockwise") }
            }
            .padding(24)
        }
    }
}

/// The chips above Home: All, your interests, then Android's fixed ones.
private struct HomeChipRow: View {
    let chips: [HomeSnapshot.Chip]
    let selected: String
    var select: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(chips) { chip in
                        FlowChip(chip.label, isSelected: chip.key == selected) { select(chip.key) }
                            .hoverHelp("Show \(chip.label) on Home")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

/// A mix: the video it starts from, then what plays well after it, played as a queue.
private struct MixCard: View {
    let mix: HomeSnapshot.Mix
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState

    private var title: String { "Mix - \(mix.seed.title)" }

    var body: some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: mix.seed.thumbnailURL) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Rectangle().fill(.quaternary)
                        }
                    }
                    .thumbnailShape()
                    .overlay(alignment: .bottomTrailing) {
                        Label("\(mix.videos.count)", systemImage: "list.and.film")
                            .thumbnailBadge()
                    }
                Text(title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                Text(mix.seed.channelName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }

    private func play() {
        let start = playerController.queue.set(mix.videos, startIndex: 0, title: title, shuffle: false)
        if let start { appState.open(start) }
    }
}

private final class CardFrames {
    var all: [String: CGRect] = [:]
}

/// The feed's version of `SeenAfterASecond`, told all the cards on screen at once.
@MainActor
private final class SeenTimer {
    private var waiting: [String: Task<Void, Never>] = [:]

    func visible(_ ids: [String], seen: @escaping (String) -> Void) {
        let now = Set(ids)
        for (id, task) in waiting where !now.contains(id) {
            task.cancel()
            waiting[id] = nil
        }
        // A card that stays on screen keeps its finished task, so it counts once.
        for id in now where waiting[id] == nil {
            waiting[id] = Task {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                seen(id)
            }
        }
    }
}

/// Android counts a card as seen once it has been at least half on screen for a second.
struct SeenAfterASecond: ViewModifier {
    var seen: () -> Void
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.5) { visible = $0 }
            .task(id: visible) { await record() }
    }

    private func record() async {
        guard visible else { return }
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        seen()
    }
}

/// A heading for one of Home's rows; clicking it opens the full page.
private struct RowHeading: View {
    let title: String
    let systemImage: String
    let section: SidebarItem
    @Environment(AppState.self) private var appState

    var body: some View {
        Button { appState.selectedSection = section } label: {
            ShelfHeading { Label(title, systemImage: systemImage).font(.title3.weight(.semibold)) }
        }
        .buttonStyle(.plain)
        .clickable()
        .tooltip("Show all")
    }
}

private struct ContinueWatchingRow: View {
    let ids: [String]
    let cardWidth: CGFloat
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let entries = ids.compactMap { id in library.data.history.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 10) {
            PageLink(HistoryPage(unfinished: true)) {
                ShelfHeading { Label("Continue Watching", systemImage: "play.circle.fill").font(.title3.weight(.semibold)) }
            }
            .buttonStyle(.plain)
            .clickable()
            .tooltip("Show all")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(entries) { entry in
                        ContinueWatchingCard(entry: entry, width: cardWidth)
                    }
                }
            }
            .pageRow()
        }
        .padding(.vertical, 14)
        // A tinted band from one edge of the page to the other. A rounded box would cut the row
        // off before it could slide under the sidebar.
        .padding(.horizontal, 16)
        .background(Color.accentColor.opacity(0.1))
        .padding(.horizontal, -16)
    }
}

private struct ContinueWatchingCard: View {
    let entry: HistoryEntry
    let width: CGFloat
    @Environment(LibraryModel.self) private var library
    @State private var isHovering = false

    var body: some View {
        VideoLink(entry.video) { card }
            .buttonStyle(.plain)
            .contextMenu {
                VideoMenuItems(video: entry.video) {
                    Button("Remove from History", systemImage: "trash") { library.removeFromHistory(entry.id) }
                }
            }
            // Beside the link rather than inside it, so a click here doesn't open the video.
            .overlay(alignment: .topTrailing) {
                IconButton("Remove from History", systemImage: "xmark") { library.removeFromHistory(entry.id) }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .clickable()
                    .padding(6)
                    .opacity(isHovering ? 1 : 0)
            }
            .onHover { isHovering = $0 }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            // A fixed size: left to fit, a two-line title would shrink the picture.
            Color.clear
                .frame(width: width, height: (width * 9 / 16).rounded())
                .overlay {
                    AsyncImage(url: entry.video.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .overlay(alignment: .bottom) { WatchedBar(videoId: entry.id) }
                .thumbnailShape()
                .overlay(alignment: .bottomTrailing) {
                    // Android shows the time left, not the length.
                    if let duration = entry.video.duration,
                       let left = Video.format(seconds: max(duration - (entry.position ?? entry.progress * duration), 0)) {
                        Text(left)
                            .thumbnailBadge()
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.video.title).font(.callout.weight(.semibold))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(entry.video.channelName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .clickable()
    }
}

private struct HomeShortsRow: View {
    let shorts: [Video]
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RowHeading(title: "Shorts", systemImage: "bolt.fill", section: .shorts)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(shorts.enumerated()), id: \.element.id) { index, short in
                        ShortsLink(ShortsSelection(shorts: shorts, index: index)) {
                            ShortCard(video: short)
                        }
                        .buttonStyle(.plain)
                        .modifier(SeenAfterASecond { library.home.shortSeen(short.id) })
                    }
                }
            }
            .pageRow()
        }
    }
}
