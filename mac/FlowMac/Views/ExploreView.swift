import SwiftUI
import FlowCore

/// Explore: YouTube's category pages (Live, Gaming, Music, News...), like the Android app's
/// Explore tab. Pick a category from the bar at the top. Landing pages are rows of videos,
/// each with a "See All"; Gaming and Music are a single grid.
struct ExploreView: View {
    // @AppStorage saves the choice in UserDefaults, so Explore reopens where you left it.
    @AppStorage("exploreCategory") private var category: ExploreCategory = .live
    @AppStorage("exploreStartCategory") private var startCategory = "LAST"
    @State private var openedOnStart = false

    var body: some View {
        ExploreCategoryPage(category: category)
            // A new id gives each category a fresh page (and a fresh load).
            .id(category)
            .onAppear {
                // "Open Explore on": once per visit, not on the way back from a video.
                guard !openedOnStart else { return }
                openedOnStart = true
                if let start = ExploreCategory(rawValue: startCategory.lowercased()) { category = start }
            }
            // The categories sit under the toolbar, as on Android. In the toolbar they were too
            // wide for a small window, and macOS hid the toolbar's items behind ">>".
            .topBar { categoryBar }
            .pageTitle("Explore")
    }

    /// Scrolls sideways when the window is too narrow for every category.
    private var categoryBar: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer {
                HStack(spacing: 8) {
                    ForEach(ExploreCategory.allCases) { item in
                        FlowChip(item.title, isSelected: item == category) { category = item }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }
}

/// Opens a shelf's full list, pushed like a video or channel.
struct ExploreSeeAll: Hashable {
    let category: ExploreCategory
    let title: String
    let moreParams: String
}

private struct ExploreCategoryPage: View {
    let category: ExploreCategory

    @State private var content: ExploreContent?
    @State private var errorMessage: String?
    /// The category's own tabs, kept while another of them loads.
    @State private var tabs: [ExploreTab] = []
    @State private var tab: ExploreTab?

    var body: some View {
        Group {
            if let content {
                ScrollView {
                    if content.shelves.isEmpty {
                        if let title = content.title {
                            Text(title).font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top])
                        }
                        ExploreGrid(content: content)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 28) {
                            ForEach(content.shelves) { shelf in
                                ShelfRow(category: category, shelf: shelf)
                            }
                        }
                        .padding(.vertical)
                    }
                }
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load \(category.title)", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    if errorMessage != unavailable {
                        Button("Try Again") { Task { await load() } }.emptyStateButton()
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            if tabs.count > 1 { tabBar }
        }
        .task(id: tab) { await load() }
    }

    private var unavailable: String { "\(category.title) isn't available in your country" }

    private var tabBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tabs, id: \.self) { item in
                    FlowChip(item.title, isSelected: item.title == (tab ?? tabs.first(where: \.isSelected))?.title) {
                        guard item != tab else { return }
                        content = nil
                        errorMessage = nil
                        tab = item
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never)
    }

    private func load() async {
        errorMessage = nil
        do {
            let page = try await SharedExplore.page(category, params: tab?.params)
            if Task.isCancelled { return }
            if tabs.isEmpty { tabs = page.tabs }
            if page.shelves.isEmpty && page.videos.isEmpty {
                errorMessage = category.isRegional ? unavailable : "YouTube has nothing here right now."
            } else {
                content = page
            }
        } catch {
            if Task.isCancelled { return }
            errorMessage = error.localizedDescription
        }
    }
}

/// A titled row of videos that scrolls sideways, with "See All" when there's more.
private struct ShelfRow: View {
    let category: ExploreCategory
    let shelf: ExploreShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.title).font(.title2.bold())
                Spacer()
                if let params = shelf.moreParams {
                    NavigationLink("See All", value: ExploreSeeAll(category: category, title: shelf.title, moreParams: params))
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                }
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(shelf.videos) { video in
                        VideoLink(video) { VideoCard(video: video) }
                            .buttonStyle(.plain)
                            .frame(width: 280)
                    }
                }
                .padding(.horizontal)
            }
            // A lazy sideways row has no height of its own, so it can stretch down the page.
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A grid of videos that loads more as you reach the end.
private struct ExploreGrid: View {
    @State var content: ExploreContent

    var body: some View {
        VideoGrid(videos: content.videos)
        if let token = content.continuation {
            LoadMoreRow { await loadMore(token) }.id(token)
        }
    }

    private func loadMore(_ token: String) async {
        do {
            let more = try await SharedExplore.more(token)
            let known = Set(content.videos.map(\.id))
            content.videos += more.videos.filter { !known.contains($0.id) }
            content.continuation = more.continuation
        } catch is CancellationError {
            return
        } catch {
            print("Explore: next page failed: \(error)")
            content.continuation = nil
        }
    }
}

/// A shelf's "See All": every video in it, as a grid.
struct ExploreSeeAllView: View {
    let seeAll: ExploreSeeAll

    @State private var content: ExploreContent?
    @State private var errorMessage: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let content {
                ScrollView { ExploreGrid(content: content) }
            } else if let errorMessage {
                LoadFailed(title: "Couldn't Load \(seeAll.title)", message: errorMessage) {
                    self.errorMessage = nil
                    attempt += 1
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageTitle(seeAll.title)
        .task(id: attempt) {
            guard content == nil else { return }
            do { content = try await SharedExplore.seeAll(seeAll.category, moreParams: seeAll.moreParams) } catch {
                if Task.isCancelled { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
