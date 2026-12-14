import Foundation

/// A YouTube channel, as stored in your subscriptions.
public struct Channel: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var name: String
    public var thumbnailURL: URL?

    public init(id: String, name: String, thumbnailURL: URL? = nil) {
        self.id = id
        self.name = name
        self.thumbnailURL = thumbnailURL
    }
}

/// One video in your watch history.
public struct HistoryEntry: Identifiable, Hashable, Sendable, Codable {
    public var id: String { video.id }
    public var video: Video
    public var watchedAt: Date
    /// How much of the video you watched, from 0 to 1.
    public var progress: Double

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
        history.insert(HistoryEntry(video: video, watchedAt: date, progress: previous?.progress ?? 0), at: 0)
        if history.count > Self.maxHistory { history.removeLast(history.count - Self.maxHistory) }
    }

    public mutating func updateProgress(videoId: String, progress: Double) {
        guard let index = history.firstIndex(where: { $0.id == videoId }) else { return }
        history[index].progress = max(history[index].progress, min(max(progress, 0), 1))
    }
}
