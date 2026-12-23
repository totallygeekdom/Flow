import Foundation
import FlowCore
import FlowShared

/// What a video card shows under DeArrow. See FlowDeArrow in mac/SharedCore.
struct DeArrowCard {
    /// DeArrow's title, or nil to keep the video's own.
    var title: String?
    /// The picture to load; nil holds the empty box until DeArrow answers ("thumbnails only").
    var imageURL: URL?
    /// What to try when `imageURL` doesn't load.
    var fallbackURL: URL?
    /// `imageURL` is DeArrow's frame, which earns the badge once it shows.
    var isDeArrowImage: Bool
    /// DeArrow hasn't answered, or its answer is old.
    var needsFetch: Bool

    fileprivate init(_ shared: SharedDeArrowCard) {
        title = shared.title
        imageURL = shared.imageUrl.flatMap(URL.init(string:))
        fallbackURL = shared.fallbackUrl.flatMap(URL.init(string:))
        isDeArrowImage = shared.isDeArrowImage
        needsFetch = shared.needsFetch
    }
}

/// Return YouTube Dislike's counts; zero where it has none.
struct VoteCounts {
    var likes: Int
    var dislikes: Int
}

/// DeArrow and Return YouTube Dislike through Android's code.
enum SharedExtras {
    /// The card from what DeArrow has already answered.
    static func deArrowCard(for video: CoreVideo, randomFrame: Bool, thumbnailsOnly: Bool) -> DeArrowCard {
        DeArrowCard(FlowDeArrow.shared.card(
            videoId: video.id, thumbnailUrl: video.thumbnailURL?.absoluteString ?? "",
            durationSeconds: Int32(video.duration ?? 0), isShort: video.isShort,
            isLive: video.isLiveOrUpcoming, isUpcoming: false,
            randomFrame: randomFrame, thumbnailsOnly: thumbnailsOnly))
    }

    /// The card once DeArrow has answered, or failed to.
    static func fetchDeArrowCard(for video: CoreVideo, randomFrame: Bool, thumbnailsOnly: Bool) async -> DeArrowCard? {
        let card = try? await FlowDeArrow.shared.fetch(
            videoId: video.id, thumbnailUrl: video.thumbnailURL?.absoluteString ?? "",
            durationSeconds: Int32(video.duration ?? 0), isShort: video.isShort,
            isLive: video.isLiveOrUpcoming, isUpcoming: false,
            randomFrame: randomFrame, thumbnailsOnly: thumbnailsOnly)
        return card.map { DeArrowCard($0) }
    }

    static func deArrowTitle(videoId: String) async -> String? {
        try? await FlowDeArrow.shared.title(videoId: videoId)
    }

    static func votes(videoId: String) async -> VoteCounts? {
        guard let counts = try? await FlowDislikes.shared.counts(videoId: videoId) else { return nil }
        // -1 is "no count".
        return VoteCounts(likes: max(Int(counts.likes), 0), dislikes: max(Int(counts.dislikes), 0))
    }
}
