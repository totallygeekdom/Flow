import Foundation

/// The Mac's library and settings, written as a backup Flow on Android can restore.
///
/// The same files Android's own Settings > Backup makes: `app_data.json` on its own, or a master
/// backup zip holding that and FlowNeuro's `engine_brain.json`.
///
/// Restoring adds to what the phone has, except past searches, blocked channels, topics you chose
/// and anything FlowNeuro learned, which the phone takes from the file. So a list the Mac has
/// nothing for is written as `null`: an empty one would clear the phone's.
public struct BackupExport {
    public var library: LibraryData
    /// What `UserDefaults` holds, by key.
    public var settings: [String: Any] = [:]
    /// The shared Subscriptions screen's `subscription_groups.json`.
    public var groupsJSON: Data?
    /// Its `subscription_checks.json`: when you subscribed to a channel, and whether its bell is on.
    public var channelChecksJSON: Data?
    /// The `searchHistory` setting, which is Android's own text for it.
    public var searchHistory: String?
    /// FlowNeuro's brain, from the shared engine.
    public var brainJSON: String?
    /// The recap's numbers, from the shared engine. Restoring a master backup replaces the phone's with these.
    public var recapJSON: String?
    public var date: Date

    public init(library: LibraryData, date: Date = .now) {
        self.library = library
        self.date = date
    }

    /// A master backup: `app_data.json`, `engine_brain.json` and `recap_stats.json`.
    public func masterBackup() throws -> Data {
        var files = [(name: AndroidBackup.appDataName, data: try appData())]
        if let brainJSON { files.append((AndroidBackup.brainName, Data(brainJSON.utf8))) }
        if let recapJSON { files.append((AndroidBackup.recapName, Data(recapJSON.utf8))) }
        return ZipWriter.archive(files)
    }

    public func appData() throws -> Data {
        let now = milliseconds(date)
        let subscriptions = subscriptionRecords()
        let (playlists, entries, videos) = playlistRecords(now)
        let settingsData = try JSONEncoder().encode(BackupSettings.export(settings))

        let root: [String: Any] = [
            "version": 2,
            "timestamp": now,
            "viewHistory": library.history.map(historyRecord),
            "searchHistory": searchRecords() ?? NSNull(),
            // The Mac has no music search; `null` leaves the phone's alone.
            "musicSearchHistory": NSNull(),
            "subscriptions": subscriptions,
            "playlists": playlists,
            "playlistVideos": entries,
            "videos": videos,
            "subscriptionGroups": groupRecords(),
            "notes": library.notes.map(noteRecord),
            "savedComments": try JSONSerialization.jsonObject(with: JSONEncoder().encode(library.savedComments)),
            // Newest first. The Mac doesn't keep when you liked a video, so a second apart keeps the order.
            "likedVideos": library.liked.enumerated().map { likedRecord($0.element, at: now - Int64($0.offset) * 1000) },
            "contentPreferences": contentPreferences() ?? NSNull(),
            "settings": try JSONSerialization.jsonObject(with: settingsData),
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Android's "Watch history" export: a YouTube Takeout list, which LibreTube and Flow read back.
    /// Videos that are files on this Mac are left out, as they mean nothing elsewhere.
    public func watchHistoryTakeout() throws -> Data {
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let items: [[String: Any]] = library.history.compactMap { entry in
            guard !entry.id.isEmpty, !entry.id.hasPrefix("local_") else { return nil }
            let channelId = entry.video.channelId ?? ""
            let channelURL = channelId.range(of: "UC[0-9A-Za-z_-]{22}", options: .regularExpression)
                .map { "https://www.youtube.com/channel/\(channelId[$0])" } ?? "https://www.youtube.com/"
            let channelName = entry.video.channelName.trimmingCharacters(in: .whitespaces)
            return [
                "header": "YouTube",
                "title": "Watched \(entry.video.title)",
                "titleUrl": "https://www.youtube.com/watch?v=\(entry.id)",
                "subtitles": [["name": channelName.isEmpty ? "YouTube" : entry.video.channelName, "url": channelURL]],
                "time": time.string(from: entry.watchedAt),
                "products": ["YouTube"],
                "activityControls": ["YouTube watch history"],
            ]
        }
        return try JSONSerialization.data(withJSONObject: items, options: [.withoutEscapingSlashes])
    }

    // MARK: Records, field for field as Android's classes have them

    private func historyRecord(_ entry: HistoryEntry) -> [String: Any] {
        let duration = entry.video.duration ?? 0
        return [
            "videoId": entry.id,
            // Unlike other records, both of these are in milliseconds.
            "position": Int64((entry.position ?? entry.progress * duration) * 1000),
            "duration": Int64(duration * 1000),
            "timestamp": milliseconds(entry.watchedAt),
            "title": entry.video.title,
            "thumbnailUrl": text(entry.video.thumbnailURL),
            "channelName": entry.video.channelName,
            "channelId": entry.video.channelId ?? "",
            "isMusic": false,
            "isShort": entry.video.isShort,
            "isLocal": false,
        ]
    }

    private struct ChannelCheck: Decodable {
        var subscribedAt: Int64?
        var lastVideoId: String?
        var lastCheckTime: Int64?
        var notify: Bool?
    }

    private func subscriptionRecords() -> [[String: Any]] {
        let checks = channelChecksJSON.flatMap { try? JSONDecoder().decode([String: ChannelCheck].self, from: $0) } ?? [:]
        return library.subscriptions.map { channel in
            let check = checks[channel.id]
            var record: [String: Any] = [
                "channelId": channel.id,
                "channelName": channel.name,
                "channelThumbnail": text(channel.thumbnailURL),
                "subscribedAt": check?.subscribedAt ?? 0,
                "lastCheckTime": check?.lastCheckTime ?? 0,
                "isNotificationEnabled": check?.notify ?? false,
                "isMusic": false,
                "lastFeedFetchAt": 0,
            ]
            record["lastVideoId"] = check?.lastVideoId
            return record
        }
    }

    private struct Group: Decodable {
        var name: String
        var channelIds: String?
        var sortOrder: Int?
    }

    private func groupRecords() -> [[String: Any]] {
        let groups = groupsJSON.flatMap { try? JSONDecoder().decode([Group].self, from: $0) } ?? []
        return groups.map { ["name": $0.name, "channelIds": $0.channelIds ?? "", "sortOrder": $0.sortOrder ?? 0] }
    }

    /// The playlists, which video is where, and each video's details once.
    private func playlistRecords(_ now: Int64) -> (playlists: [[String: Any]], entries: [[String: Any]], videos: [[String: Any]]) {
        var playlists: [[String: Any]] = []
        var entries: [[String: Any]] = []
        var videos: [String: Video] = [:]
        var order: [String] = []

        func add(_ list: [Video], to id: String) {
            for (index, video) in list.enumerated() {
                if videos[video.id] == nil {
                    videos[video.id] = video
                    order.append(video.id)
                }
                entries.append(["playlistId": id, "videoId": video.id, "position": index, "addedAt": now - Int64(index) * 1000])
            }
        }
        func playlist(
            _ id: String, _ name: String, description: String, thumbnail: String, isPrivate: Bool,
            createdAt: Int64, count: Int, isUserCreated: Bool
        ) -> [String: Any] {
            [
                "id": id, "name": name, "description": description, "thumbnailUrl": thumbnail,
                "isPrivate": isPrivate, "createdAt": createdAt, "videoCount": count,
                "isMusic": false, "isUserCreated": isUserCreated,
            ]
        }

        if !library.watchLater.isEmpty {
            let id = AndroidRecords.watchLaterId
            playlists.append(playlist(
                id, "Watch Later", description: "Your watch later list", thumbnail: "", isPrivate: true,
                createdAt: now, count: library.watchLater.count, isUserCreated: true))
            add(library.watchLater, to: id)
        }
        for list in library.userPlaylists {
            let id = list.name == LibraryData.savedShortsName ? AndroidRecords.savedShortsId : list.id
            // A cover that is a file on this Mac means nothing on the phone.
            let cover = list.customCover.flatMap { $0.isFileURL ? nil : $0 }
            var record = playlist(
                id, list.name, description: list.description ?? "", thumbnail: text(list.videos.first?.thumbnailURL),
                isPrivate: true, createdAt: milliseconds(list.createdAt), count: list.videos.count, isUserCreated: true)
            record["customCover"] = cover?.absoluteString
            playlists.append(record)
            add(list.videos, to: id)
        }
        // Saved YouTube playlists: the Mac loads their videos from YouTube, so it has none to send.
        for saved in library.savedPlaylists {
            playlists.append(playlist(
                saved.id, saved.title, description: "", thumbnail: text(saved.thumbnailURL), isPrivate: false,
                createdAt: milliseconds(saved.savedAt ?? date), count: saved.videoCount ?? 0, isUserCreated: false))
        }
        return (playlists, entries, order.compactMap { videos[$0] }.map { videoRecord($0, at: now) })
    }

    private func videoRecord(_ video: Video, at now: Int64) -> [String: Any] {
        [
            "id": video.id,
            "title": video.title,
            "channelName": video.channelName,
            "channelId": video.channelId ?? "",
            "thumbnailUrl": text(video.thumbnailURL),
            "duration": Int(video.duration ?? 0),
            "viewCount": video.viewCount ?? 0,
            "uploadDate": video.publishedText ?? "",
            "description": "",
            "channelThumbnailUrl": text(video.channelThumbnailURL),
            "timestamp": now,
            "savedAt": now,
            "isMusic": false,
        ]
    }

    private func likedRecord(_ video: Video, at likedAt: Int64) -> [String: Any] {
        var record: [String: Any] = [
            "videoId": video.id,
            "title": video.title,
            "thumbnail": text(video.thumbnailURL),
            "channelName": video.channelName,
            "likedAt": likedAt,
            "isMusic": false,
            "durationSeconds": Int(video.duration ?? 0),
        ]
        record["channelId"] = video.channelId
        return record
    }

    private func noteRecord(_ note: Note) -> [String: Any] {
        var record: [String: Any] = [
            "id": note.id,
            "targetId": note.targetId,
            "kind": note.kind == .video ? "Video" : "Channel",
            "text": note.text,
            "updatedAt": max(0, milliseconds(note.info.updatedAt)),
        ]
        record["title"] = note.info.title
        record["channelName"] = note.kind == .video ? note.info.channelName : nil
        record["channelId"] = note.info.channelId
        record["thumbnailUrl"] = note.info.thumbnailURL?.absoluteString
        record["durationSeconds"] = note.info.duration.map { Int($0) }
        record["subscriberCountText"] = note.info.subscriberText
        record["position"] = note.info.position
        return record
    }

    private struct Search: Decodable {
        var id: String?
        var query: String?
        var timestamp: Int64?
        var type: String?
    }

    /// Past searches, without the filters each ran with: Android's file writes those differently.
    private func searchRecords() -> [[String: Any]]? {
        let stored = searchHistory.flatMap { try? JSONDecoder().decode([Search].self, from: Data($0.utf8)) } ?? []
        let records: [[String: Any]] = stored.compactMap { search in
            guard let query = search.query, !query.isEmpty else { return nil }
            return [
                "id": search.id ?? UUID().uuidString, "query": query,
                "timestamp": search.timestamp ?? 0, "type": search.type ?? "TEXT",
            ]
        }
        return records.isEmpty ? nil : records
    }

    /// Android sets the phone's topics and blocked channels to exactly these, so without the
    /// brain (where the topics are) none are written.
    private func contentPreferences() -> [String: Any]? {
        guard let brainJSON,
              let brain = try? JSONSerialization.jsonObject(with: Data(brainJSON.utf8)) as? [String: Any] else { return nil }
        return [
            "preferredTopics": brain["preferredTopics"] as? [String] ?? [],
            "blockedTopics": brain["blockedTopics"] as? [String] ?? [],
            "blockedChannels": library.blockedChannels.map(\.id),
        ]
    }

    private func text(_ url: URL?) -> String { url?.absoluteString ?? "" }

    private func milliseconds(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
}
