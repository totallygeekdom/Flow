import Foundation

/// One top-level comment under a video.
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
    /// Loads the replies (shared engine only); nil when there are none or they can't be loaded.
    public var repliesToken: String?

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
public struct CommentsPage: Sendable {
    public var comments: [Comment]
    /// "1,234 Comments", from the first page only.
    public var countText: String?
    public var continuation: String?

    public init(comments: [Comment], countText: String? = nil, continuation: String? = nil) {
        self.comments = comments
        self.countText = countText
        self.continuation = continuation
    }
}

/// What the `next` endpoint gives a video page: Up next, plus the token that
/// loads its comments (YouTube doesn't send comments with the page itself).
public struct WatchNext: Sendable {
    public var related: [Video]
    public var commentsToken: String?
    /// Only the shared engine reads chapters; FlowCore's own parser leaves this empty.
    public var chapters: [Chapter]

    /// The watch page's like count (shared engine only); nil when YouTube sends none.
    public var likeCount: Int?

    public init(related: [Video], commentsToken: String?, chapters: [Chapter] = [], likeCount: Int? = nil) {
        self.likeCount = likeCount
        self.related = related
        self.commentsToken = commentsToken
        self.chapters = chapters
    }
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

/// Reads comments from the `next` endpoint.
///
/// Newer responses list `commentViewModel`s that only hold a key; the text,
/// author and like count sit in `frameworkUpdates` as `commentEntityPayload`s.
/// Older ones send a `commentRenderer` with everything inline. We accept both.
enum CommentParser {
    /// The token in a video's `next` response that fetches its first comments.
    static func firstToken(in json: JSON) -> String? {
        let sections = json.all("itemSectionRenderer").filter {
            $0["sectionIdentifier"]?.string == "comment-item-section"
        }
        return sections.first?.all("continuationCommand").first?["token"]?.string
    }

    static func page(from json: JSON) -> CommentsPage {
        CommentsPage(
            comments: comments(from: json),
            countText: json.all("commentsHeaderRenderer").first?["countText"]?.text,
            continuation: ContinuationParser.token(in: json)
        )
    }

    static func comments(from json: JSON) -> [Comment] {
        var payloads: [String: Comment] = [:]
        for payload in json.all("commentEntityPayload") {
            if let comment = entity(from: payload) { payloads[comment.id] = comment }
        }
        // `all` returns both the outer and inner `commentViewModel`; only the inner has the id.
        let ordered = json.all("commentViewModel").compactMap { $0["commentId"]?.string }
        var seen = Set<String>()
        var result = ordered.compactMap { id in seen.insert(id).inserted ? payloads[id] : nil }
        // Entity payloads with no view model (shouldn't happen, but don't drop them).
        if result.isEmpty { result = Array(payloads.values) }

        let legacy = json.all("commentRenderer").compactMap(renderer(from:))
        return result + legacy.filter { seen.insert($0.id).inserted }
    }

    static func entity(from payload: JSON) -> Comment? {
        let properties = payload["properties"]
        guard let id = properties?["commentId"]?.string,
              let text = properties?["content"]?["content"]?.string else { return nil }
        let author = payload["author"]
        let toolbar = payload["toolbar"]
        return Comment(
            id: id,
            author: author?["displayName"]?.string ?? "",
            authorChannelId: author?["channelId"]?.string,
            avatarURL: author?["avatarThumbnailUrl"]?.string.flatMap(URL.init(string:)),
            text: text,
            publishedText: properties?["publishedTime"]?.string,
            likeText: likeText(toolbar?["likeCountNotliked"]?.string),
            replyCount: toolbar?["replyCount"]?.string.flatMap(SearchParser.leadingCount) ?? 0
        )
    }

    static func renderer(from renderer: JSON) -> Comment? {
        guard let id = renderer["commentId"]?.string, let text = renderer["contentText"]?.text else { return nil }
        return Comment(
            id: id,
            author: renderer["authorText"]?.text ?? "",
            authorChannelId: renderer["authorEndpoint"]?["browseEndpoint"]?["browseId"]?.string,
            avatarURL: SearchParser.bestThumbnail(renderer["authorThumbnail"]),
            text: text,
            publishedText: renderer["publishedTimeText"]?.text,
            likeText: likeText(renderer["voteCount"]?.text),
            replyCount: renderer["replyCount"]?.int ?? 0
        )
    }

    /// YouTube sends " " or "0" when there are no likes.
    private static func likeText(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty, trimmed != "0" else { return nil }
        return trimmed
    }
}
