import Foundation

/// Turns one Android record at a time into the Mac's own types.
///
/// Kept apart from reading the zip, so device sync can use the same translation.
/// Android's times are milliseconds since 1970; the Mac uses `Date`, and seconds for durations.
public enum AndroidRecords {
    /// Android's fixed ids for its two built-in playlists.
    public static let watchLaterId = "watch_later"
    public static let savedShortsId = "saved_shorts"

    public static func channel(_ item: AndroidBackup.Subscription) -> Channel {
        Channel(id: item.channelId, name: item.channelName.nonEmpty ?? item.channelId, thumbnailURL: item.channelThumbnail.asURL)
    }

    public static func historyEntry(_ item: AndroidBackup.HistoryItem) -> HistoryEntry {
        // Unlike other records, a history entry's duration is in milliseconds too.
        let position = Double(item.position ?? 0) / 1000
        let duration = Double(item.duration ?? 0) / 1000
        let video = Video(
            id: item.videoId,
            title: item.title.nonEmpty ?? untitled,
            channelName: item.channelName ?? "",
            channelId: item.channelId.nonEmpty,
            duration: duration > 0 ? duration : nil,
            thumbnailURL: item.thumbnailUrl.asURL,
            isShort: item.isShort ?? false
        )
        let progress = duration > 0 ? min(max(position / duration, 0), 1) : 0
        var entry = HistoryEntry(video: video, watchedAt: date(item.timestamp), progress: progress)
        entry.position = position
        return entry
    }

    public static func video(_ item: AndroidBackup.LikedVideo) -> Video {
        let seconds = Double(item.durationSeconds ?? 0)
        return Video(
            id: item.videoId,
            title: item.title.nonEmpty ?? untitled,
            channelName: item.channelName ?? "",
            duration: seconds > 0 ? seconds : nil,
            thumbnailURL: item.thumbnail.asURL
        )
    }

    public static func video(_ item: AndroidBackup.VideoItem, isShort: Bool = false) -> Video {
        let seconds = Double(item.duration ?? 0)
        let views = Int(item.viewCount ?? 0)
        return Video(
            id: item.id,
            title: item.title.nonEmpty ?? untitled,
            channelName: item.channelName ?? "",
            channelId: item.channelId.nonEmpty,
            duration: seconds > 0 ? seconds : nil,
            viewCount: views > 0 ? views : nil,
            thumbnailURL: item.thumbnailUrl.asURL,
            channelThumbnailURL: item.channelThumbnailUrl.asURL,
            publishedText: item.uploadDate.nonEmpty,
            isShort: isShort
        )
    }

    /// A playlist made in Flow, keeping Android's id. `videos` come in playlist order.
    public static func userPlaylist(_ item: AndroidBackup.PlaylistItem, videos: [Video]) -> UserPlaylist {
        let name = item.id == savedShortsId ? LibraryData.savedShortsName : (item.name.nonEmpty ?? "Untitled playlist")
        var playlist = UserPlaylist(id: item.id, name: name, videos: videos, createdAt: date(item.createdAt))
        playlist.description = item.description?.isEmpty == false ? item.description : nil
        // A cover that was a file on the phone isn't in the backup.
        playlist.customCover = item.customCover.flatMap { $0.hasPrefix("file:") ? nil : Optional($0).asURL }
        return playlist
    }

    /// A YouTube playlist that was saved (`isUserCreated` is false). The Mac loads its videos from YouTube.
    public static func savedPlaylist(_ item: AndroidBackup.PlaylistItem) -> Playlist {
        var playlist = Playlist(id: item.id, title: item.name.nonEmpty ?? "Untitled playlist",
                                videoCount: item.videoCount, thumbnailURL: item.thumbnailUrl.asURL)
        playlist.savedAt = date(item.createdAt)
        return playlist
    }

    /// A note on a video or a channel. Nil for an empty one, or a kind this app doesn't know.
    public static func note(_ item: AndroidBackup.NoteItem) -> Note? {
        guard let kind = item.kind.flatMap({ Note.Kind(rawValue: $0.lowercased()) }),
              let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let seconds = Double(item.durationSeconds ?? 0)
        // A channel's note keeps the channel's picture as its thumbnail.
        let info = NoteInfo(
            updatedAt: date(item.updatedAt), title: item.title.nonEmpty, channelName: item.channelName.nonEmpty,
            channelId: item.channelId.nonEmpty, thumbnailURL: item.thumbnailUrl.asURL ?? item.channelAvatarUrl.asURL,
            duration: seconds > 0 ? seconds : nil, subscriberText: item.subscriberCountText.nonEmpty,
            position: item.position
        )
        return Note(kind: kind, targetId: item.targetId, text: text, info: info)
    }

    public static func date(_ milliseconds: Int64?) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds ?? 0) / 1000)
    }

    private static let untitled = "Untitled video"
}

extension Optional where Wrapped == String {
    /// Android writes "" where it has nothing.
    var nonEmpty: String? { self?.isEmpty == false ? self : nil }
    var asURL: URL? { nonEmpty.flatMap { URL(string: $0) } }
}
