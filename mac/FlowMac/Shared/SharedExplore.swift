import Foundation
import FlowShared

/// Explore's categories, in the Android app's order.
enum ExploreCategory: String, CaseIterable, Identifiable {
    case live, gaming, music, news, sports, learning, fashion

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
        }
    }
}

/// One Explore page: a landing page of shelves, or a grid of videos (Gaming, Music's chart,
/// a shelf's "see all"). `continuation` loads more of the grid.
struct ExploreContent {
    var title: String?
    var shelves: [ExploreShelf] = []
    var videos: [CoreVideo] = []
    var continuation: String?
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
    static func page(_ category: ExploreCategory) async throws -> ExploreContent {
        content(from: try await FlowExplore.shared.page(category: category.shared))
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
            continuation: page.continuation
        )
    }
}
