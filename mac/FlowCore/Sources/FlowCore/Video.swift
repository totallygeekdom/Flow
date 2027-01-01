import Foundation

/// A single video as the app shows it in lists and on the video page.
///
/// This mirrors the fields the Android app's InnerTube layer returns.
/// Step 2 of the plan fills these in from real YouTube responses.
public struct Video: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var title: String
    public var channelName: String
    public var channelId: String?
    public var duration: TimeInterval?
    public var viewCount: Int?
    public var thumbnailURL: URL?
    /// The channel's round picture, when the list that gave us this video included it.
    public var channelThumbnailURL: URL?
    /// When the video was uploaded. Known for subscription feed items.
    public var publishedAt: Date?
    /// e.g. "3 days ago", when YouTube gives text instead of a date.
    public var publishedText: String?
    /// Stored as an optional so library files saved before this field existed still load.
    private var shortFlag: Bool?

    private var liveFlag: Bool?

    /// Live now, or a premiere or stream still to come.
    public var isLiveOrUpcoming: Bool {
        get { liveFlag ?? false }
        set { liveFlag = newValue ? true : nil }
    }

    /// A YouTube Short (vertical, under a minute or so).
    public var isShort: Bool {
        get { shortFlag ?? false }
        set { shortFlag = newValue ? true : nil }
    }

    public init(
        id: String,
        title: String,
        channelName: String,
        channelId: String? = nil,
        duration: TimeInterval? = nil,
        viewCount: Int? = nil,
        thumbnailURL: URL? = nil,
        channelThumbnailURL: URL? = nil,
        publishedAt: Date? = nil,
        publishedText: String? = nil,
        isShort: Bool = false
    ) {
        self.id = id
        self.title = title
        self.channelName = channelName
        self.channelId = channelId
        self.duration = duration
        self.viewCount = viewCount
        self.thumbnailURL = thumbnailURL
        self.channelThumbnailURL = channelThumbnailURL
        self.publishedAt = publishedAt
        self.publishedText = publishedText
        self.shortFlag = isShort ? true : nil
    }

    /// Formats the duration like YouTube does: "4:05" or "1:02:03".
    public var formattedDuration: String? {
        guard let duration else { return nil }
        return Self.format(seconds: duration)
    }

    /// Formats seconds like YouTube does: "4:05" or "1:02:03".
    public static func format(seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

/// A link YouTube opens as an untitled list of videos (`watchVideosUrl` in `YouTubeLink.kt`).
public enum WatchVideosLink {
    public static let limit = 50

    /// The YouTube videos among `ids`, each once and in order. Files on this Mac have no such id.
    public static func youTubeIds(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter {
            $0.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil && seen.insert($0).inserted
        }
    }

    /// Holds the first `limit` of them. Nil when none is a YouTube video.
    public static func url(_ ids: [String]) -> String? {
        let listed = youTubeIds(ids).prefix(limit)
        return listed.isEmpty ? nil : "https://www.youtube.com/watch_videos?video_ids=" + listed.joined(separator: ",")
    }
}
