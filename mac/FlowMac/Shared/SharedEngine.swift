import Foundation
import FlowCore
import FlowShared

/// The bridge to Flow's shared Kotlin core: the Android app's own YouTube code,
/// compiled for the Mac (see mac/SharedCore). Kotlin `suspend` functions show up
/// in Swift as `async throws`, so calling them looks like any other Swift API.
///
/// While the shared core is new, it's opt-in from Settings, and the Swift client in
/// FlowCore stays as the default.
enum SharedEngine {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "useSharedEngine") }

    /// One page of video results, and the token for the next.
    static func searchVideos(_ query: String, continuation: String? = nil) async throws -> SearchResults {
        let page = try await FlowYouTube.shared.searchVideos(query: query, continuation: continuation)
        var results = SearchResults(
            shorts: page.videos.filter(\.isShort).map(video(from:)),
            videos: page.videos.filter { !$0.isShort }.map(video(from:))
        )
        results.continuation = page.continuation
        return results
    }

    static func suggestions(for query: String) async throws -> [String] {
        try await FlowYouTube.shared.suggestions(query: query)
    }

    private static func video(from shared: SharedVideo) -> Video {
        Video(
            id: shared.id,
            title: shared.title,
            channelName: shared.channelName,
            channelId: shared.channelId.isEmpty ? nil : shared.channelId,
            duration: shared.durationSeconds > 0 ? TimeInterval(shared.durationSeconds) : nil,
            viewCount: shared.viewCount > 0 ? Int(shared.viewCount) : nil,
            thumbnailURL: URL(string: shared.thumbnailUrl),
            publishedText: shared.uploadDate.isEmpty ? nil : shared.uploadDate,
            isShort: shared.isShort
        )
    }
}
