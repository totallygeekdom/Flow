import Foundation
import FlowShared

/// Explore's categories, in the Android app's order.
enum ExploreCategory: String, CaseIterable, Identifiable {
    case live, gaming, music, news, sports, learning, fashion, podcasts, shopping, originals, courses

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live"
        case .gaming: "Gaming"
        case .music: "Music"
        case .news: "News"
        case .sports: "Sports"
        case .learning: "Learning"
        case .fashion: "Fashion & Beauty"
        case .podcasts: "Podcasts"
        case .shopping: "Shopping"
        case .originals: "Originals"
        case .courses: "Courses"
        }
    }

    var systemImage: String {
        switch self {
        case .live: "dot.radiowaves.left.and.right"
        case .gaming: "gamecontroller"
        case .music: "music.note"
        case .news: "newspaper"
        case .sports: "trophy"
        case .learning: "lightbulb"
        case .fashion: "sparkles"
        case .podcasts: "mic"
        case .shopping: "bag"
        case .originals: "play.rectangle"
        case .courses: "graduationcap"
        }
    }

    fileprivate var shared: SharedExploreCategory {
        switch self {
        case .live: .live
        case .gaming: .gaming
        case .music: .music
        case .news: .news
        case .sports: .sports
        case .learning: .learning
        case .fashion: .fashion
        case .podcasts: .podcasts
        case .shopping: .shopping
        case .originals: .originals
        case .courses: .courses
        }
    }

    /// YouTube doesn't offer this page in every country.
    var isRegional: Bool { shared.isRegional }
}

/// One Explore page: a landing page of shelves, or a grid of videos (Gaming, Music's chart,
/// a shelf's "see all"). `continuation` loads more of the grid.
struct ExploreContent {
    var title: String?
    var shelves: [ExploreShelf] = []
    var videos: [CoreVideo] = []
    var continuation: String?
    var tabs: [ExploreTab] = []
}

/// One of a category's own tabs (News has several).
struct ExploreTab: Hashable {
    let title: String
    let params: String?
    let isSelected: Bool
}

struct ExploreShelf: Identifiable {
    let id: Int
    let title: String
    let videos: [CoreVideo]
    /// Opens the shelf's full list ("See All"), when YouTube offers one.
    let moreParams: String?
}

/// Android's Explore code (FlowExplore in mac/SharedCore). The Swift client has no Explore,
/// so this always uses the shared engine, whatever the beta setting says.
enum SharedExplore {
    static func page(_ category: ExploreCategory, params: String? = nil) async throws -> ExploreContent {
        content(from: try await FlowExplore.shared.page(category: category.shared, params: params))
    }

    static func seeAll(_ category: ExploreCategory, moreParams: String) async throws -> ExploreContent {
        content(from: try await FlowExplore.shared.seeAll(category: category.shared, moreParams: moreParams))
    }

    static func more(_ continuation: String) async throws -> ExploreContent {
        content(from: try await FlowExplore.shared.more(continuation: continuation))
    }

    private static func content(from page: SharedExplorePage) -> ExploreContent {
        ExploreContent(
            title: page.title,
            shelves: page.shelves.enumerated().map { index, shelf in
                ExploreShelf(id: index, title: shelf.title, videos: shelf.videos.map(SharedEngine.video(from:)), moreParams: shelf.moreParams)
            },
            videos: page.videos.map(SharedEngine.video(from:)),
            continuation: page.continuation,
            tabs: page.tabs.map { ExploreTab(title: $0.title, params: $0.params, isSelected: $0.selected) }
        )
    }
}
