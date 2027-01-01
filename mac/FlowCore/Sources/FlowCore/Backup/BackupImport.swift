import Foundation

/// The parts of a backup you can choose to bring in.
public enum BackupPart: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case subscriptions, history, liked, watchLater, playlists, blockedChannels, notes, savedComments, recommendations, recap, settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .subscriptions: "Subscriptions"
        case .history: "Watch history"
        case .liked: "Liked videos"
        case .watchLater: "Watch Later"
        case .playlists: "Playlists and Saved Shorts"
        case .blockedChannels: "Blocked channels"
        case .notes: "Notes"
        case .savedComments: "Saved comments"
        case .recommendations: "Recommendations"
        case .recap: "Flow Recap statistics"
        case .settings: "Settings"
        }
    }

    /// Parts that live in the library file. The app handles the others itself.
    public var isInLibrary: Bool { self != .recommendations && self != .recap && self != .settings }
}

/// What to do with library items already on this Mac.
public enum BackupMode: String, CaseIterable, Identifiable, Sendable {
    /// Keep everything here and add what's missing.
    case add
    /// Empty each chosen part first, then fill it from the backup.
    case replace

    public var id: String { rawValue }
}

/// An Android backup translated into the Mac's own types, ready to merge into a library.
public struct BackupLibrary: Sendable {
    public private(set) var library = LibraryData()
    /// Things in the backup that won't come across, in words, with how many.
    public private(set) var skipped: [String] = []

    public init(_ backup: AndroidBackup) {
        let app = backup.appData
        var music = 0
        var localFiles = 0
        var missingVideos = 0

        // Blocked channels and hidden Shorts come as bare ids, and likes and playlists have no
        // channel pictures, so remember every channel the backup names.
        var channels: [String: Channel] = [:]
        for video in app.videos ?? [] {
            Self.remember(id: video.channelId, name: video.channelName, picture: video.channelThumbnailUrl, in: &channels)
        }
        for item in app.viewHistory ?? [] {
            Self.remember(id: item.channelId, name: item.channelName, picture: nil, in: &channels)
        }
        for item in app.subscriptions ?? [] {
            Self.remember(id: item.channelId, name: item.channelName, picture: item.channelThumbnail, in: &channels)
        }
        func channel(_ id: String) -> Channel { channels[id] ?? Channel(id: id, name: id) }

        for item in app.subscriptions ?? [] {
            if item.isMusic == true { music += 1; continue }
            library.subscriptions.append(channel(item.channelId))
            if let time = item.subscribedAt, time > 0 { library.subscribedDates[item.channelId] = AndroidRecords.date(time) }
        }
        library.subscriptions = Self.byName(Self.unique(library.subscriptions))

        for item in app.viewHistory ?? [] {
            if item.isMusic == true { music += 1; continue }
            if item.isLocal == true { localFiles += 1; continue }
            var entry = AndroidRecords.historyEntry(item)
            entry.video.channelThumbnailURL = entry.video.channelId.flatMap { channels[$0]?.thumbnailURL }
            library.history.append(entry)
        }
        library.history = Self.unique(library.history.sorted { $0.watchedAt > $1.watchedAt })

        for item in (app.likedVideos ?? []).sorted(by: { ($0.likedAt ?? 0) > ($1.likedAt ?? 0) }) {
            if item.isMusic == true { music += 1; continue }
            library.liked.append(AndroidRecords.video(item))
            if let time = item.likedAt, time > 0 { library.likedDates[item.videoId] = AndroidRecords.date(time) }
        }
        library.liked = Self.unique(library.liked)

        // Playlists hold ids; the videos themselves are listed once, separately.
        let videosById = Dictionary((app.videos ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = Dictionary(grouping: app.playlistVideos ?? [], by: \.playlistId)
        func videos(in playlistId: String, shorts: Bool = false) -> [Video] {
            // Android shows a playlist by position, smallest first.
            let ordered = (rows[playlistId] ?? []).sorted { ($0.position ?? 0) < ($1.position ?? 0) }
            return Self.unique(ordered.compactMap { row in
                guard let item = videosById[row.videoId] else { missingVideos += 1; return nil }
                return AndroidRecords.video(item, isShort: shorts)
            })
        }

        library.watchLater = videos(in: AndroidRecords.watchLaterId)
        for item in (app.playlists ?? []).sorted(by: { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }) {
            if item.id == AndroidRecords.watchLaterId { continue }
            let isSavedShorts = item.id == AndroidRecords.savedShortsId
            if item.isMusic == true, !isSavedShorts { music += 1; continue }
            if item.isUserCreated == false, !isSavedShorts {
                library.savedPlaylists.append(AndroidRecords.savedPlaylist(item))
            } else {
                library.userPlaylists.append(AndroidRecords.userPlaylist(item, videos: videos(in: item.id, shorts: isSavedShorts)))
            }
        }

        library.blockedChannels = Self.byName(Self.unique((app.contentPreferences?.blockedChannels ?? []).map(channel)))
        let shortsHidden = app.settings?.stringSets?["subscription_shorts_excluded_channels"] ?? []
        library.shortsHiddenChannels = Self.byName(Self.unique(shortsHidden.map(channel)))

        library.restoreNotes((app.notes ?? []).compactMap(AndroidRecords.note))
        library.restoreSavedComments(app.savedComments ?? [])

        note(music, "music item", "music items")
        note(localFiles, "video file on the phone", "video files on the phone")
        note(missingVideos, "playlist entry without video details", "playlist entries without video details")
        note(app.searchHistory?.count ?? 0, "past search", "past searches")
    }

    /// How many items the backup has for a part of the library.
    public func count(_ part: BackupPart) -> Int {
        switch part {
        case .subscriptions: library.subscriptions.count
        case .history: library.history.count
        case .liked: library.liked.count
        case .watchLater: library.watchLater.count
        case .playlists: library.userPlaylists.count + library.savedPlaylists.count
        case .blockedChannels: library.blockedChannels.count
        case .notes: library.videoNotes.count + library.channelNotes.count
        case .savedComments: library.savedComments.count
        case .recommendations, .recap, .settings: 0
        }
    }

    // MARK: Merging

    /// `current` with the chosen `parts` of this backup merged in, and how many items each part gained.
    /// A part the backup has nothing for is left alone, even when replacing.
    public func merged(into current: LibraryData, parts: Set<BackupPart>, mode: BackupMode) -> (library: LibraryData, added: [BackupPart: Int]) {
        var result = current
        var added: [BackupPart: Int] = [:]
        for part in BackupPart.allCases where parts.contains(part) && part.isInLibrary && count(part) > 0 {
            var base = result
            if mode == .replace { Self.empty(part, in: &base) }
            let before = Self.ids(part, in: base)
            add(part, to: &base)
            added[part] = Self.ids(part, in: base).subtracting(before).count
            result = base
        }
        return (result, added)
    }

    private func add(_ part: BackupPart, to data: inout LibraryData) {
        // The Mac's own times win; the backup's fill the gaps.
        data.subscribedDates.merge(library.subscribedDates) { mine, _ in mine }
        data.likedDates.merge(library.likedDates) { mine, _ in mine }
        switch part {
        case .subscriptions:
            data.subscriptions = Self.byName(Self.unique(data.subscriptions + library.subscriptions))
            data.shortsHiddenChannels = Self.unique(data.shortsHiddenChannels + library.shortsHiddenChannels)
        case .history:
            data.history = Self.mergedHistory(data.history, library.history)
        case .liked:
            // A video you disliked here stays disliked.
            let disliked = Set(data.dislikedVideoIds)
            data.liked = Self.unique(data.liked + library.liked.filter { !disliked.contains($0.id) })
        case .watchLater:
            data.watchLater = Self.unique(data.watchLater + library.watchLater)
        case .playlists:
            data.savedPlaylists = Self.unique(data.savedPlaylists + library.savedPlaylists)
            let alreadyHere = data.userPlaylists.count
            for playlist in library.userPlaylists {
                // Same id: imported before. Same name: Saved Shorts, or a playlist you made in both apps.
                let match = data.userPlaylists.firstIndex { $0.id == playlist.id }
                    ?? data.userPlaylists.prefix(alreadyHere).firstIndex { $0.name == playlist.name }
                if let match {
                    data.userPlaylists[match].videos = Self.unique(data.userPlaylists[match].videos + playlist.videos)
                } else {
                    data.userPlaylists.append(playlist)
                }
            }
        case .blockedChannels:
            data.blockedChannels = Self.unique(data.blockedChannels + library.blockedChannels)
        case .notes:
            // A note already written here stays as it is.
            let here = Set(data.notes.map(\.id))
            data.restoreNotes(library.notes.filter { !here.contains($0.id) })
        case .savedComments:
            data.restoreSavedComments(library.savedComments.filter { !data.hasSavedComment($0.id) })
        case .recommendations, .recap, .settings:
            break
        }
    }

    private static func empty(_ part: BackupPart, in data: inout LibraryData) {
        switch part {
        case .subscriptions:
            data.subscriptions = []
            data.shortsHiddenChannels = []
        case .history: data.history = []
        case .liked: data.liked = []
        case .watchLater: data.watchLater = []
        case .playlists:
            data.userPlaylists = []
            data.savedPlaylists = []
        case .blockedChannels: data.blockedChannels = []
        case .notes:
            data.videoNotes = [:]
            data.channelNotes = [:]
            data.noteInfo = [:]
        case .savedComments: data.savedComments = []
        case .recommendations, .recap, .settings: break
        }
    }

    /// What `added` counts. For playlists that's the videos in them as well as the playlists.
    private static func ids(_ part: BackupPart, in data: LibraryData) -> Set<String> {
        switch part {
        case .subscriptions: Set(data.subscriptions.map(\.id))
        case .history: Set(data.history.map(\.id))
        case .liked: Set(data.liked.map(\.id))
        case .watchLater: Set(data.watchLater.map(\.id))
        case .playlists:
            Set(data.savedPlaylists.map(\.id) + data.userPlaylists.flatMap { list in [list.id] + list.videos.map { "\(list.id)/\($0.id)" } })
        case .blockedChannels: Set(data.blockedChannels.map(\.id))
        case .notes: Set(data.notes.map(\.id))
        case .savedComments: Set(data.savedComments.map(\.id))
        case .recommendations, .recap, .settings: []
        }
    }

    /// One entry per video, newest first. Where both sides have a video, the later watch decides
    /// where to resume, and the furthest progress is kept.
    private static func mergedHistory(_ here: [HistoryEntry], _ there: [HistoryEntry]) -> [HistoryEntry] {
        var byId: [String: HistoryEntry] = [:]
        for entry in here + there {
            guard let other = byId[entry.id] else { byId[entry.id] = entry; continue }
            var kept = entry.watchedAt > other.watchedAt ? entry : other
            kept.progress = max(entry.progress, other.progress)
            byId[entry.id] = kept
        }
        let sorted = byId.values.sorted { ($0.watchedAt, $0.id) > ($1.watchedAt, $1.id) }
        return sorted
    }

    // MARK: Helpers

    private mutating func note(_ count: Int, _ one: String, _ many: String) {
        if count > 0 { skipped.append("\(count) \(count == 1 ? one : many)") }
    }

    private static func remember(id: String?, name: String?, picture: String?, in channels: inout [String: Channel]) {
        guard let id = id.nonEmpty else { return }
        let known = channels[id]
        guard let name = name.nonEmpty ?? known?.name else { return }
        channels[id] = Channel(id: id, name: name, thumbnailURL: picture.asURL ?? known?.thumbnailURL)
    }

    private static func byName(_ channels: [Channel]) -> [Channel] {
        channels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Drops later repeats, keeping the order.
    private static func unique<Item: Identifiable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }
}
