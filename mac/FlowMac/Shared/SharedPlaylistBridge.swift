import Foundation
import FlowCore
import FlowShared

/// Android's playlist sort orders and playlist file (see FlowPlaylist.kt).
extension SharedEngine {
    static func sortedPlaylistIds(_ videos: [CoreVideo], order: String) -> [String] {
        FlowPlaylist.shared.sortedIds(videos: videos.map(sharedPlaylistVideo), order: order)
    }

    static func playlistFileName(_ name: String) -> String {
        FlowPlaylist.shared.fileName(playlistName: name)
    }

    static func playlistFileText(name: String, videos: [CoreVideo]) -> String {
        FlowPlaylist.shared.fileText(name: name, videos: videos.map(sharedPlaylistVideo),
                                     nowMillis: Int64(Foundation.Date().timeIntervalSince1970 * 1000))
    }

    private static func sharedPlaylistVideo(_ video: CoreVideo) -> SharedPlaylistVideo {
        SharedPlaylistVideo(
            id: video.id,
            title: video.title,
            channelName: video.channelName,
            channelId: video.channelId ?? "",
            thumbnailUrl: video.thumbnailURL?.absoluteString ?? "",
            channelThumbnailUrl: video.channelThumbnailURL?.absoluteString ?? "",
            durationSeconds: Int32(video.duration ?? 0),
            viewCount: Int64(video.viewCount ?? 0),
            uploadDate: video.publishedText ?? ""
        )
    }
}
