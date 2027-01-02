import FlowCore
import FlowShared
import Foundation

@MainActor
enum SharedVideoDetails {
    /// A video's title, channel and length, or nil when YouTube doesn't give them.
    static func look(up videoId: String) async -> MissingVideoDetails? {
        guard let found = try? await FlowImport.shared.videoDetails(videoId: videoId) else { return nil }
        return MissingVideoDetails(
            title: found.title, channelName: found.channelName, channelId: found.channelId,
            duration: TimeInterval(found.durationSeconds), viewCount: Int(found.viewCount),
            thumbnailURL: URL(string: found.thumbnailUrl))
    }
}
