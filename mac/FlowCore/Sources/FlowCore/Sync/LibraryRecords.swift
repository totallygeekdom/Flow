import Foundation

/// The library written as the records Android Flow syncs, and merged records written back into it.
///
/// Records are Android's canonical JSON (sync/canonical), one per line, by collection. The merging
/// itself happens in the shared Kotlin core (`SharedLibrarySync`), with Android's own rules.
public enum LibraryRecords {
    public static let watchHistory = "watch_history"
    public static let playlists = "playlists"
    public static let likes = "likes"
    public static let subscribedChannels = "subscribed_channels"

    static let watchLaterSyncId = "reserved:watch-later"

    struct WatchRecord: Codable {
        var videoId: String
        var title, channelName, channelId, thumbnailUrl: String?
        var watchedAtMs: Int64?
        var progress: Double?
        var durationSeconds: Int64?
        var isMusic, isShort, deleted: Bool?
    }

    struct ItemRecord: Codable {
        var videoId: String
        var position, addedAtMs: Int64?
        var deleted: Bool?
        var title, channelName, channelId, thumbnailUrl: String?
        var durationSeconds: Int64?
    }

    struct PlaylistRecord: Codable {
        var syncId: String
        var origin, youtubeId, title: String?
        var isMusic, isUserCreated, isProtected: Bool?
        var createdAtMs: Int64?
        var deleted: Bool?
        var items: [ItemRecord]?
    }

    struct LikeRecord: Codable {
        var kind, id, state: String
        var updatedAtMs: Int64?
        var title, channelName, thumbnailUrl: String?
    }

    struct ChannelRecord: Codable {
        var channelId: String
        var name, avatarUrl: String?
        var subscribedAtMs: Int64?
        var isMusic, deleted: Bool?
    }

    // MARK: - Reading the library

    /// Videos that are files on this Mac stay here, as Android leaves its own out of sync.
    private static func shared(_ id: String) -> Bool { !id.hasPrefix("local_") }

    public static func records(from library: LibraryData) -> [String: [String]] {
        let history = library.history.filter { shared($0.id) }.map { entry in
            WatchRecord(
                videoId: entry.id, title: entry.video.title, channelName: entry.video.channelName,
                channelId: entry.video.channelId ?? "", thumbnailUrl: entry.video.thumbnailURL?.absoluteString ?? "",
                watchedAtMs: milliseconds(entry.watchedAt), progress: entry.progress,
                durationSeconds: Int64(entry.video.duration ?? 0), isShort: entry.video.isShort)
        }

        func items(_ videos: [Video], in playlist: String) -> [ItemRecord] {
            videos.filter { shared($0.id) }.enumerated().map { at, video in
                ItemRecord(
                    videoId: video.id, position: Int64(at),
                    addedAtMs: milliseconds(library.addedDates[LibraryData.addedKey(playlist, video.id)]),
                    title: video.title, channelName: video.channelName, channelId: video.channelId ?? "",
                    thumbnailUrl: video.thumbnailURL?.absoluteString ?? "", durationSeconds: Int64(video.duration ?? 0))
            }
        }

        var lists = [
            PlaylistRecord(
                syncId: watchLaterSyncId, origin: "local", title: "Watch Later", isUserCreated: true, isProtected: true,
                items: items(library.watchLater, in: AndroidRecords.watchLaterId))
        ]
        lists += library.userPlaylists.map { playlist in
            let shorts = playlist.name == LibraryData.savedShortsName
            return PlaylistRecord(
                syncId: shorts ? AndroidRecords.savedShortsId : playlist.id, origin: "local", title: playlist.name,
                isUserCreated: true, createdAtMs: milliseconds(playlist.createdAt),
                items: items(playlist.videos, in: playlist.id))
        }
        // A saved YouTube playlist: the Mac keeps no videos for it, so it sends none.
        lists += library.savedPlaylists.map {
            PlaylistRecord(syncId: $0.id, origin: "youtube", youtubeId: $0.id, title: $0.title, isUserCreated: false, items: [])
        }

        let liked = library.liked.filter { shared($0.id) }.map { video in
            LikeRecord(
                kind: "video", id: video.id, state: "liked", updatedAtMs: milliseconds(library.likedDates[video.id]),
                title: video.title, channelName: video.channelName, thumbnailUrl: video.thumbnailURL?.absoluteString ?? "")
        }

        let channels = library.subscriptions.map {
            ChannelRecord(
                channelId: $0.id, name: $0.name, avatarUrl: $0.thumbnailURL?.absoluteString ?? "",
                subscribedAtMs: milliseconds(library.subscribedDates[$0.id]))
        }

        return [
            watchHistory: lines(history),
            playlists: lines(lists),
            likes: lines(liked),
            subscribedChannels: lines(channels),
        ]
    }

    // MARK: - Writing merged records

    /// Writes `merged` into the library. Only a record marked deleted removes anything: whatever the
    /// merge didn't mention stays, such as something added while the sync was running.
    public static func apply(_ merged: [String: [String]], to library: inout LibraryData) {
        apply(history: decode(merged[watchHistory]), to: &library)
        apply(playlists: decode(merged[playlists]), to: &library)
        apply(likes: decode(merged[likes]), to: &library)
        apply(channels: decode(merged[subscribedChannels]), to: &library)
    }

    private static func apply(history records: [WatchRecord], to library: inout LibraryData) {
        var entries = Dictionary(library.history.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for record in records {
            if record.deleted == true {
                entries[record.videoId] = nil
                continue
            }
            let watchedAt = date(record.watchedAtMs)
            var entry = entries[record.videoId]
                ?? HistoryEntry(video: video(record), watchedAt: watchedAt, progress: 0)
            entry.watchedAt = max(entry.watchedAt, watchedAt)
            let progress = min(max(record.progress ?? 0, 0), 1)
            if progress > entry.progress || entries[record.videoId] == nil {
                entry.progress = progress
                if let duration = entry.video.duration, duration > 0 { entry.position = progress * duration }
            }
            entries[record.videoId] = entry
        }
        // Newest first; the id settles equal times so the order doesn't shuffle between syncs.
        library.history = entries.values.sorted { ($0.watchedAt, $1.id) > ($1.watchedAt, $0.id) }
    }

    private static func apply(playlists records: [PlaylistRecord], to library: inout LibraryData) {
        for record in records where record.isMusic != true {
            if record.syncId == watchLaterSyncId {
                library.watchLater = videos(record, in: AndroidRecords.watchLaterId, current: library.watchLater, newestFirst: true, dates: &library.addedDates)
            } else if record.origin == "youtube" {
                let id = record.youtubeId ?? record.syncId
                if record.deleted == true {
                    library.savedPlaylists.removeAll { $0.id == id }
                } else if !library.isSaved(id) {
                    let thumbnail = record.items?.first?.thumbnailUrl.asURL
                    library.savedPlaylists.append(
                        Playlist(id: id, title: record.title.nonEmpty ?? "Untitled playlist", videoCount: record.items?.count, thumbnailURL: thumbnail))
                }
            } else {
                let shorts = record.syncId == AndroidRecords.savedShortsId
                let at = library.userPlaylists.firstIndex { shorts ? $0.name == LibraryData.savedShortsName : $0.id == record.syncId }
                if record.deleted == true {
                    // Android never deletes its two built-in playlists.
                    if let at, !shorts { library.userPlaylists.remove(at: at) }
                    continue
                }
                let name = shorts ? LibraryData.savedShortsName : (record.title.nonEmpty ?? "Untitled playlist")
                var playlist = at.map { library.userPlaylists[$0] }
                    ?? UserPlaylist(id: record.syncId, name: name, createdAt: date(record.createdAtMs))
                playlist.name = name
                playlist.videos = videos(record, in: playlist.id, current: playlist.videos, newestFirst: false, dates: &library.addedDates)
                if let at { library.userPlaylists[at] = playlist } else { library.userPlaylists.append(playlist) }
            }
        }
    }

    private static func videos(
        _ record: PlaylistRecord, in playlist: String, current: [Video], newestFirst: Bool, dates: inout [String: Date]
    ) -> [Video] {
        let known = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var mentioned = Set<String>()
        var merged: [Video] = []
        for item in (record.items ?? []).sorted(by: { ($0.position ?? 0, $0.videoId) < ($1.position ?? 0, $1.videoId) }) {
            mentioned.insert(item.videoId)
            if item.deleted == true { continue }
            merged.append(known[item.videoId] ?? video(item))
            let key = LibraryData.addedKey(playlist, item.videoId)
            if let added = item.addedAtMs, added > 0 { dates[key] = date(added) }
        }
        let others = current.filter { !mentioned.contains($0.id) }
        return newestFirst ? others + merged : merged + others
    }

    private static func apply(likes records: [LikeRecord], to library: inout LibraryData) {
        // Music likes are left for when the Mac has Flow Music.
        for record in records where record.kind == "video" {
            if record.state == "liked" {
                library.dislikedVideoIds.removeAll { $0 == record.id }
                if let time = record.updatedAtMs, time > 0 { library.likedDates[record.id] = date(time) }
                if !library.isLiked(record.id) {
                    library.liked.append(
                        Video(
                            id: record.id, title: record.title.nonEmpty ?? "Untitled video",
                            channelName: record.channelName ?? "", thumbnailURL: record.thumbnailUrl.asURL))
                }
            } else {
                library.liked.removeAll { $0.id == record.id }
                library.likedDates[record.id] = nil
                if record.state == "disliked", !library.isDisliked(record.id) { library.dislikedVideoIds.append(record.id) }
            }
        }
        let dates = library.likedDates
        // Newest like first. Likes with no date keep the order they had.
        library.liked = library.liked.enumerated().sorted { a, b in
            let (x, y) = (dates[a.element.id] ?? .distantPast, dates[b.element.id] ?? .distantPast)
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
    }

    private static func apply(channels records: [ChannelRecord], to library: inout LibraryData) {
        for record in records {
            if record.deleted == true {
                library.subscriptions.removeAll { $0.id == record.channelId }
                library.subscribedDates[record.channelId] = nil
                continue
            }
            if let time = record.subscribedAtMs, time > 0 { library.subscribedDates[record.channelId] = date(time) }
            if !library.isSubscribed(record.channelId) {
                // Newest first, as the Mac and Android keep them.
                library.subscriptions.insert(
                    Channel(id: record.channelId, name: record.name.nonEmpty ?? record.channelId, thumbnailURL: record.avatarUrl.asURL),
                    at: 0)
            }
        }
    }

    // MARK: - Small conversions

    private static func video(_ record: WatchRecord) -> Video {
        let seconds = Double(record.durationSeconds ?? 0)
        return Video(
            id: record.videoId, title: record.title.nonEmpty ?? "Untitled video", channelName: record.channelName ?? "",
            channelId: record.channelId.nonEmpty, duration: seconds > 0 ? seconds : nil,
            thumbnailURL: record.thumbnailUrl.asURL, isShort: record.isShort ?? false)
    }

    private static func video(_ item: ItemRecord) -> Video {
        let seconds = Double(item.durationSeconds ?? 0)
        return Video(
            id: item.videoId, title: item.title.nonEmpty ?? "Untitled video", channelName: item.channelName ?? "",
            channelId: item.channelId.nonEmpty, duration: seconds > 0 ? seconds : nil, thumbnailURL: item.thumbnailUrl.asURL)
    }

    static func milliseconds(_ date: Date?) -> Int64 {
        Int64(((date?.timeIntervalSince1970 ?? 0) * 1000).rounded())
    }

    private static func date(_ milliseconds: Int64?) -> Date { AndroidRecords.date(milliseconds) }

    private static func lines<Record: Encodable>(_ records: [Record]) -> [String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return records.compactMap { record in
            (try? encoder.encode(record)).map { String(decoding: $0, as: UTF8.self) }
        }
    }

    private static func decode<Record: Decodable>(_ lines: [String]?) -> [Record] {
        let decoder = JSONDecoder()
        return (lines ?? []).compactMap { try? decoder.decode(Record.self, from: Data($0.utf8)) }
    }
}
