import Foundation
import FlowCore
import FlowShared

/// What a playlist file holds; `kind` is Android's name for one of its own lists, or empty.
struct PlaylistFileContents {
    var name: String
    var about: String
    var kind: String
    var videos: [CoreVideo]
}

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

    static func playlistExportText(name: String, description: String, kind: String, videos: [CoreVideo]) -> String {
        FlowPlaylist.shared.exportText(name: name, description: description, kind: kind,
                                       videos: videos.map(sharedPlaylistVideo),
                                       nowMillis: Int64(Foundation.Date().timeIntervalSince1970 * 1000))
    }

    static func readPlaylistFile(_ text: String) -> (file: PlaylistFileContents?, tooNew: Bool) {
        let read = FlowPlaylist.shared.read(text: text)
        let file = read.file.map { file in
            PlaylistFileContents(name: file.name, about: file.about, kind: file.kind,
                                 videos: file.videos.map(coreVideo))
        }
        return (file, read.tooNew)
    }

    private static func coreVideo(_ video: SharedPlaylistVideo) -> CoreVideo {
        CoreVideo(
            id: video.id,
            title: video.title,
            channelName: video.channelName,
            channelId: video.channelId.isEmpty ? nil : video.channelId,
            duration: video.durationSeconds > 0 ? Double(video.durationSeconds) : nil,
            viewCount: video.viewCount > 0 ? Int(video.viewCount) : nil,
            thumbnailURL: URL(string: video.thumbnailUrl),
            channelThumbnailURL: video.channelThumbnailUrl.isEmpty ? nil : URL(string: video.channelThumbnailUrl),
            publishedText: video.uploadDate.isEmpty ? nil : video.uploadDate
        )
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
