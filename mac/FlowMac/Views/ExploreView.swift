import SwiftUI
import FlowCore

/// Explore: YouTube's category pages (Live, Gaming, Music, News...), like the Android app's
/// Explore tab. Pick a category from the bar at the top. Landing pages are rows of videos,
/// each with a "See All"; Gaming and Music are a single grid.
struct ExploreView: View {
    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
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
                guard !openedOnStart, !isSwipeUnderlay else { return }
                openedOnStart = true
                if let start = ExploreCategory(rawValue: startCategory.lowercased()) { category = start }
            }
            .navigationTitle("Explore")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Category", selection: $category) {
                        ForEach(ExploreCategory.allCases) { category in
                            Label(category.title, systemImage: category.systemImage).tag(category)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelStyle(.titleOnly)
                }
            }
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

    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
    /// The pages loaded so far, for the copy shown under a back swipe.
    @MainActor private static var loaded: [ExploreCategory: ExploreContent] = [:]
    @State private var content: ExploreContent?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let content = content ?? (isSwipeUnderlay ? Self.loaded[category] : nil) {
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
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if !isSwipeUnderlay { await load() } }
    }

    private func load() async {
        errorMessage = nil
        do {
            let page = try await SharedExplore.page(category)
            if page.shelves.isEmpty && page.videos.isEmpty {
                errorMessage = "YouTube has nothing here right now."
            } else {
                content = page
                Self.loaded[category] = page
            }
        } catch {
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
                        NavigationLink(value: video) { VideoCard(video: video) }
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
        .navigationTitle(seeAll.title)
        .task(id: attempt) {
            guard content == nil else { return }
            do { content = try await SharedExplore.seeAll(seeAll.category, moreParams: seeAll.moreParams) } catch {
                if Task.isCancelled { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
