import Foundation

/// One top-level comment under a video.
/// A custom emoji's picture, in place of part of a comment's text.
public struct CommentEmoji: Hashable, Sendable {
    /// The part it stands in for, counted in UTF-16.
    public var start: Int
    public var length: Int
    public var url: URL

    public init(start: Int, length: Int, url: URL) {
        self.start = start
        self.length = length
        self.url = url
    }
}

public struct Comment: Identifiable, Hashable, Sendable {
    public let id: String
    public var author: String
    public var authorChannelId: String?
    public var avatarURL: URL?
    public var text: String
    public var publishedText: String?
    /// As YouTube shows it, e.g. "1.2K". Nil when nobody liked it.
    public var likeText: String?
    public var replyCount: Int
    /// Loads the replies; nil when there are none or they can't be loaded.
    public var repliesToken: String?
    /// Set on the pinned comment: who pinned it, as YouTube words it.
    public var pinnedText: String?
    /// The GIF or picture under the text.
    public var imageURL: URL?
    public var imageWidth = 0
    public var imageHeight = 0
    /// Where the Timed order places the comment, in seconds.
    public var timedSeconds: Int?
    public var emojis: [CommentEmoji] = []

    public init(id: String, author: String, authorChannelId: String? = nil, avatarURL: URL? = nil,
                text: String, publishedText: String? = nil, likeText: String? = nil, replyCount: Int = 0,
                repliesToken: String? = nil) {
        self.id = id
        self.author = author
        self.authorChannelId = authorChannelId
        self.avatarURL = avatarURL
        self.text = text
        self.publishedText = publishedText
        self.likeText = likeText
        self.replyCount = replyCount
        self.repliesToken = repliesToken
    }
}

/// A page of comments.
/// One order comments can be read in, and the token that reads them that way.
public struct CommentSort: Sendable, Hashable {
    public let title: String
    public let token: String

    public init(title: String, token: String) {
        self.title = title
        self.token = token
    }
}

public struct CommentsPage: Sendable {
    public var comments: [Comment]
    /// "1,234 Comments", from the first page only.
    public var countText: String?
    public var continuation: String?
    /// The section's sort menu (Top, then Newest), on its first page.
    public var sorts: [CommentSort] = []

    public init(comments: [Comment], countText: String? = nil, continuation: String? = nil) {
        self.comments = comments
        self.countText = countText
        self.continuation = continuation
    }
}

/// One channel of a collaboration video.
public struct Collaborator: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var avatarURL: URL?
    public var subscriberText: String?

    public init(id: String, name: String, avatarURL: URL?, subscriberText: String?) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.subscriberText = subscriberText
    }
}

/// What the `next` endpoint gives a video page: Up next, plus the token that
/// loads its comments (YouTube doesn't send comments with the page itself).
public struct WatchNext: Sendable {
    public var related: [Video]
    public var commentsToken: String?
    public var chapters: [Chapter]

    /// The watch page's like count; nil when YouTube sends none.
    public var likeCount: Int?
    /// "248K subscribers", as the watch page words it.
    public var subscriberText: String?
    /// Where a stream's chat starts, live or replayed.
    public var liveChatToken: String?
    public var chatReplayToken: String?
    /// The "most replayed" curve over the seek bar.
    public var heatmap: Heatmap?
    /// Playlists, Mixes and Shorts shelves listed among the related videos.
    public var shelves: [RelatedShelf] = []
    /// The "#tags" above the title, without the "#".
    public var hashtags: [String] = []
    /// What else the description lists: songs, linked videos and "How this was made".
    public var extras = DescriptionExtras()
    /// Where the next page of [related] loads from.
    public var relatedContinuation: String?
    public var commentsTurnedOff = false

    public init(related: [Video], commentsToken: String?, chapters: [Chapter] = [], likeCount: Int? = nil) {
        self.likeCount = likeCount
        self.related = related
        self.commentsToken = commentsToken
        self.chapters = chapters
    }
}

/// The parts of a description that aren't its text.
public struct DescriptionExtras: Hashable, Sendable {
    /// A song the video uses; `videoId` is empty when there's nothing to open.
    public struct Song: Hashable, Sendable {
        public var title: String
        public var artist: String
        public var album: String
        public var thumbnailURL: URL?
        public var videoId: String

        public init(title: String, artist: String, album: String, thumbnailURL: URL?, videoId: String) {
            self.title = title
            self.artist = artist
            self.album = album
            self.thumbnailURL = thumbnailURL
            self.videoId = videoId
        }
    }

    /// A video the description links on a line of its own.
    public struct LinkedVideo: Hashable, Sendable {
        public var videoId: String
        public var start: Double
        public var title: String

        public init(videoId: String, start: Double, title: String) {
            self.videoId = videoId
            self.start = start
            self.title = title
        }
    }

    public var songs: [Song] = []
    public var songsTitle = ""
    public var videos: [LinkedVideo] = []
    public var disclosureTitle = ""
    public var disclosureText = ""

    public init() {}
}

/// A named part of a video, starting at `start` seconds.
public struct Chapter: Hashable, Sendable, Identifiable {
    public var title: String
    public var start: Double
    public var thumbnailURL: URL?

    public var id: Double { start }

    public init(title: String, start: Double, thumbnailURL: URL? = nil) {
        self.title = title
        self.start = start
        self.thumbnailURL = thumbnailURL
    }

    /// The chapter playing at `time`: the last one that starts at or before it.
    public static func current(in chapters: [Chapter], at time: Double) -> Chapter? {
        chapters.last { $0.start <= time + 0.5 }
    }
}

/// How often each part of a video is replayed.
public struct Heatmap: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var seconds: Double
        /// 0 to 1.
        public var intensity: Double

        public init(seconds: Double, intensity: Double) {
            self.seconds = seconds
            self.intensity = intensity
        }
    }

    public var points: [Point]
    /// The stretch YouTube labels "Most replayed".
    public var peak: ClosedRange<Double>?
    public var peakLabel: String

    public init(points: [Point], peak: ClosedRange<Double>?, peakLabel: String) {
        self.points = points
        self.peak = peak
        self.peakLabel = peakLabel
    }
}

/// A playlist card or a Shorts shelf among the related videos, placed after `after` of them.
public struct RelatedShelf: Identifiable, Sendable {
    public enum Content: Sendable {
        case playlist(Playlist, byline: String)
        case shorts(title: String, [Video])
    }

    public var after: Int
    public var content: Content

    public var id: String {
        switch content {
        case .playlist(let playlist, _): playlist.id
        case .shorts(_, let shorts): "shorts-\(after)-\(shorts.first?.id ?? "")"
        }
    }

    public init(after: Int, content: Content) {
        self.after = after
        self.content = content
    }
}
