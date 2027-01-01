import AVFoundation
import FlowCore
import Foundation

/// Android's "Find earlier downloads": media files in the download folders that Flow has no record
/// of, after a reinstall for example, read back so they show in Downloads and play offline.
enum DownloadRecovery {
    /// What AVFoundation can play. Android also takes .webm and .mkv, which the Mac can't open.
    private static let video: Set<String> = ["mp4", "mov", "m4v"]
    private static let audio: Set<String> = ["m4a", "mp3", "aac"]

    /// The media files in `folders` and the playlist folders directly inside them.
    nonisolated static func files(in folders: [URL]) -> [URL] {
        var found: [URL] = []
        var seen: Set<String> = []
        let manager = FileManager.default
        func add(_ folder: URL, deeper: Bool) {
            let contents = (try? manager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for url in contents {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    if deeper { add(url, deeper: false) }
                } else if video.contains(url.pathExtension.lowercased()) || audio.contains(url.pathExtension.lowercased()),
                          seen.insert(url.standardizedFileURL.path).inserted {
                    found.append(url)
                }
            }
        }
        for folder in folders { add(folder, deeper: true) }
        return found
    }

    /// The download `url` is recorded as. A file whose comment names its video, as yt-dlp writes,
    /// keeps that id; any other counts as a file on this Mac.
    static func item(for url: URL) async -> DownloadManager.Item? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds else { return nil }
        let metadata = (try? await asset.load(.metadata)) ?? []
        var videoId: String?
        var artist = ""
        var title = ""
        for entry in metadata {
            guard let text = try? await entry.load(.stringValue) else { continue }
            if entry.commonKey == .commonKeyArtist { artist = text }
            if entry.commonKey == .commonKeyTitle { title = text }
            if videoId == nil, text.contains("youtu"), case .video(let id, _) = await SharedEngine.submission(text) {
                videoId = id
            }
        }
        let id = videoId ?? LocalMedia.prefix + "recovered_\(hash(url.path))"
        let isAudio = audio.contains(url.pathExtension.lowercased())
        return DownloadManager.Item(
            id: id,
            title: title.isEmpty ? url.deletingPathExtension().lastPathComponent : title,
            channelName: artist.isEmpty ? "Local File" : artist,
            path: url.path,
            date: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now,
            audioOnly: isAudio,
            quality: "Local",
            duration: duration.isFinite ? duration : nil,
            thumbnail: videoId == nil && !isAudio
                ? await LocalMediaStore.thumbnail(asset, id: Int64(hash(url.path) >> 1), duration: duration) : nil)
    }

    /// FNV-1a: the same path always gives the same number.
    private nonisolated static func hash(_ path: String) -> UInt64 {
        path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}
