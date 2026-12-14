import Foundation

/// A YouTube channel, as stored in your subscriptions.
public struct Channel: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var name: String
    public var thumbnailURL: URL?
    /// e.g. "1.2M subscribers". Only known from search results.
    public var subscriberText: String?

    public init(id: String, name: String, thumbnailURL: URL? = nil, subscriberText: String? = nil) {
        self.id = id
        self.name = name
        self.thumbnailURL = thumbnailURL
        self.subscriberText = subscriberText
    }
}

/// A YouTube playlist.
public struct Playlist: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var title: String
    public var channelName: String
    public var videoCount: Int?
    public var thumbnailURL: URL?

    public init(id: String, title: String, channelName: String = "", videoCount: Int? = nil, thumbnailURL: URL? = nil) {
        self.id = id
        self.title = title
        self.channelName = channelName
        self.videoCount = videoCount
        self.thumbnailURL = thumbnailURL
    }
}

/// Everything a search can return, grouped by kind.
public struct SearchResults: Sendable, Equatable {
    public var channels: [Channel] = []
    public var shorts: [Video] = []
    public var playlists: [Playlist] = []
    public var videos: [Video] = []

    public init(channels: [Channel] = [], shorts: [Video] = [], playlists: [Playlist] = [], videos: [Video] = []) {
        self.channels = channels
        self.shorts = shorts
        self.playlists = playlists
        self.videos = videos
    }

    public var isEmpty: Bool { channels.isEmpty && shorts.isEmpty && playlists.isEmpty && videos.isEmpty }
}

/// One video in your watch history.
public struct HistoryEntry: Identifiable, Hashable, Sendable, Codable {
    public var id: String { video.id }
    public var video: Video
    public var watchedAt: Date
    /// How much of the video you watched, from 0 to 1.
    public var progress: Double
    /// Where you stopped, in seconds, for resuming. Optional so older files still load.
    public var position: Double?

    public init(video: Video, watchedAt: Date = .now, progress: Double = 0) {
        self.video = video
        self.watchedAt = watchedAt
        self.progress = progress
    }
}

/// Everything the library saves: subscriptions and watch history.
public struct LibraryData: Codable, Sendable, Equatable {
    public var subscriptions: [Channel] = []
    /// Newest first.
    public var history: [HistoryEntry] = []

    public init() {}

    public static let maxHistory = 2_000

    public func isSubscribed(_ channelId: String) -> Bool {
        subscriptions.contains { $0.id == channelId }
    }

    /// Adds `video` to the top of the history, or moves it there if already present.
    public mutating func recordWatch(_ video: Video, at date: Date = .now) {
        let previous = history.first { $0.id == video.id }
        history.removeAll { $0.id == video.id }
        var entry = HistoryEntry(video: video, watchedAt: date, progress: previous?.progress ?? 0)
        entry.position = previous?.position
        history.insert(entry, at: 0)
        if history.count > Self.maxHistory { history.removeLast(history.count - Self.maxHistory) }
    }

    public mutating func updateProgress(videoId: String, progress: Double, position: Double? = nil) {
        guard let index = history.firstIndex(where: { $0.id == videoId }) else { return }
        history[index].progress = max(history[index].progress, min(max(progress, 0), 1))
        if let position { history[index].position = position }
    }

    /// Where to resume `videoId`: nil if never watched, barely started, or nearly finished.
    public func resumePosition(videoId: String, duration: Double) -> Double? {
        guard let position = history.first(where: { $0.id == videoId })?.position,
              position >= 10, duration <= 0 || position < duration - 15 else { return nil }
        return position
    }
}
