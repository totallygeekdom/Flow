import SwiftUI
import FlowCore

/// Home, laid out like Android's on a tablet: a grid of up to three columns, with the Continue
/// Watching and Shorts rows after the first full row.
struct HomeView: View {
    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
    @Environment(LibraryModel.self) private var library
    @AppStorage("homeSubscriptionsEnabled") private var subscriptionsOnHome = true
    @AppStorage("homeShortsShelfEnabled") private var shortsShelf = true
    @AppStorage("hideWatchedVideosFromHome") private var hideWatched = false
    @AppStorage("watchedThreshold") private var watchedThreshold = "ALMOST_FINISHED"
    @AppStorage("continueWatchingEnabled") private var continueWatching = true
    @AppStorage("hideWatchedShorts") private var hideWatchedShorts = true
    @AppStorage("homeNewVideosButtonEnabled") private var newVideosButton = true

    /// Android's "Cards per row", set under Settings > Playback.
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue

    private var home: HomeModel { library.home }
    private var state: HomeSnapshot { home.snapshot }

    var body: some View {
        content
            .navigationTitle("Home")
            .toolbar {
                Button { home.refresh() } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh (⌘R)")
                .disabled(state.isLoading || state.isRefreshing)
            }
            .onAppear {
                guard !isSwipeUnderlay else { return }
                library.showHome()
            }
            .onDisappear {
                guard !isSwipeUnderlay else { return }
                home.hide()
            }
            .onChange(of: library.subscriptionFeed) { library.updateHome() }
            .onChange(of: [subscriptionsOnHome, shortsShelf, hideWatched, continueWatching, hideWatchedShorts]) {
                library.updateHome()
            }
            .onChange(of: watchedThreshold) { library.updateHome() }
    }

    @ViewBuilder
    private var content: some View {
        if state.cards.isEmpty && (state.isLoading || state.version == 0) {
            ProgressView("Finding videos for you…")
        } else if state.cards.isEmpty {
            ContentUnavailableView {
                Label("Nothing Here Yet", systemImage: "sparkles")
            } description: {
                Text(state.error ?? "Search for something and watch a few videos, or subscribe to channels. FlowNeuro learns what you like, right here on your Mac.")
            } actions: {
                Button("Refresh") { home.refresh() }
            }
        } else {
            feed
        }
    }

    private var feed: some View {
        GeometryReader { window in
            let width = max(window.size.width - 32, 0)
            let preference = FeedColumns(rawValue: feedColumns) ?? .auto
            let columns = preference.count(width: width)
            // A single card stays the size an automatic column would be.
            let widest: CGFloat = preference == .one ? width / CGFloat(FeedColumns.auto.count(width: width)) : .infinity
            let grid = Array(repeating: GridItem(.flexible(maximum: widest), spacing: 16, alignment: .top), count: columns)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 20) {
                        Color.clear.frame(height: 0).id("top")
                        LazyVGrid(columns: grid, spacing: 20) {
                            ForEach(state.cards.prefix(columns)) { card($0) }
                        }
                        if !state.continueWatchingIds.isEmpty {
                            ContinueWatchingRow(ids: state.continueWatchingIds, cardWidth: min(max(width / 2.6, 260), 380))
                        }
                        if shortsShelf && !state.shorts.isEmpty {
                            HomeShortsRow(shorts: state.shorts)
                        }
                        LazyVGrid(columns: grid, spacing: 20) {
                            ForEach(state.cards.dropFirst(columns)) { card($0) }
                        }
                        footer
                    }
                    .padding(16)
                }
                .overlay(alignment: .top) {
                    if state.hasNewVideos && newVideosButton {
                        Button {
                            home.showNewVideos()
                            scroll.scrollTo("top", anchor: .top)
                        } label: {
                            Label("New videos", systemImage: "arrow.up")
                        }
                        .modifier(GlassProminentButton())
                        .padding(.top, 8)
                    }
                }
            }
        }
    }

    private func card(_ card: HomeSnapshot.Card) -> some View {
        VideoGridCell(video: card.video, showsNotInterested: true,
                      reason: card.fromChannelMemory ? "From a channel you watch" : nil)
            .help(card.why)
            .onAppear { home.cardAppeared(card.id) }
            .modifier(SeenAfterASecond { home.cardSeen(card.id) })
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

/// Android counts a card as seen once it has been at least half on screen for a second.
struct SeenAfterASecond: ViewModifier {
    var seen: () -> Void
    @State private var visible = false

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content
                .onScrollVisibilityChange(threshold: 0.5) { visible = $0 }
                .task(id: visible) { await record() }
        } else {
            content
                .onAppear { visible = true }
                .onDisappear { visible = false }
                .task(id: visible) { await record() }
        }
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
            HStack {
                Image(systemName: systemImage)
                Text(title).font(.title3.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .help("Open \(title)")
    }
}

private struct ContinueWatchingRow: View {
    let ids: [String]
    let cardWidth: CGFloat
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let entries = ids.compactMap { id in library.data.history.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 8) {
            RowHeading(title: "Continue Watching", systemImage: "play.circle.fill", section: .library)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.video) { card(entry) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove from History") { library.removeFromHistory(entry.id) }
                            }
                    }
                }
            }
        }
    }

    private func card(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    AsyncImage(url: entry.video.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .overlay(alignment: .bottom) { WatchedBar(videoId: entry.id) }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) {
                    // Android shows the time left, not the length.
                    if let duration = entry.video.duration,
                       let left = Video.format(seconds: max(duration - (entry.position ?? entry.progress * duration), 0)) {
                        Text(left)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.video.title).font(.callout.weight(.semibold)).lineLimit(2)
                    Text(entry.video.channelName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { library.removeFromHistory(entry.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove from History")
            }
        }
        .frame(width: cardWidth)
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
                        NavigationLink(value: ShortsSelection(shorts: shorts, index: index)) {
                            ShortCard(video: short)
                        }
                        .buttonStyle(.plain)
                        .modifier(SeenAfterASecond { library.home.shortSeen(short.id) })
                    }
                }
            }
        }
    }
}

/// Liquid Glass where the system has it.
private struct GlassProminentButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}
