import Foundation
import FlowShared
import FlowCore

/// Android's Shorts tab feed (mac/SharedCore's FlowShorts).
enum SharedShorts {
    private static var shared: FlowShorts { FlowShorts.shared }

    /// The same folder Home and the Kotlin brain use.
    private static func start() async throws {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/SharedNeuro", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await shared.start(directory: directory.path)
    }

    /// The first reels, seeded from what's in the library.
    static func open(_ data: LibraryData) async throws -> [CoreVideo] {
        try await start()
        try await shared.update(
            library: SharedHome.sharedLibrary(data, feed: []),
            savedShorts: (data.savedShortsPlaylist?.videos ?? []).map(SharedRecommendations.sharedVideo)
        )
        return try await shared.openFeed().map(SharedEngine.video(from:))
    }

    static func nextPage() async throws -> [CoreVideo] {
        try await shared.nextPage().map(SharedEngine.video(from:))
    }

    /// The list with more like `video` taking every other place after it.
    static func wantMore(like video: CoreVideo, in shorts: [CoreVideo], at index: Int) async throws -> [CoreVideo] {
        try await shared.wantMoreLikeThis(
            video: SharedRecommendations.sharedVideo(video),
            queue: shorts.map(SharedRecommendations.sharedVideo),
            currentIndex: Int32(index)
        ).map(SharedEngine.video(from:))
    }

    /// A Short that stayed on screen, so the feed doesn't send it again soon.
    static func recordShown(_ id: String) async {
        do {
            try await start()
            try await shared.recordShown(videoId: id)
        } catch {
            print("Shorts: couldn't record a shown Short: \(error)")
        }
    }

    /// A Short watched long enough to seed what follows.
    static func noteDwell(_ id: String) {
        shared.noteDwell(videoId: id)
    }

    static func isBlocked(_ video: CoreVideo) async -> Bool {
        let blocked = try? await shared.isBlocked(
            channelId: video.channelId ?? "", title: video.title, channelName: video.channelName
        )
        return blocked?.boolValue ?? false
    }

    static func evictChannel(_ channelId: String) {
        shared.evictChannel(channelId: channelId)
    }
}
