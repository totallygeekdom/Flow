import Foundation

/// What another app's export file holds, in the Mac's own types.
///
/// The shared engine reads the files (`FlowImport`); this is what it found, ready to add to the library.
public struct ImportedData: Sendable, Equatable {
    public var channels: [Channel] = []
    public var history: [HistoryEntry] = []
    /// Newest like first.
    public var liked: [Video] = []
    public var playlists: [ImportedPlaylist] = []
    /// Videos a Takeout lists only as adverts.
    public var adVideoIds: [String] = []
    /// Music in the file, which Flow Mac leaves out for now.
    public var music = 0

    public init() {}

    /// The parts of the library that adding this can change.
    public var parts: Set<BackupPart> {
        var parts: Set<BackupPart> = []
        if !channels.isEmpty { parts.insert(.subscriptions) }
        if !history.isEmpty || !adVideoIds.isEmpty { parts.insert(.history) }
        if !liked.isEmpty { parts.insert(.liked) }
        if playlists.contains(where: \.isWatchLater) { parts.insert(.watchLater) }
        if playlists.contains(where: { !$0.isWatchLater }) { parts.insert(.playlists) }
        return parts
    }
}

public struct ImportedPlaylist: Sendable, Equatable {
    public var id: String
    public var name: String
    public var description: String
    /// Nil means now.
    public var createdAt: Date?
    /// Goes to Watch Later, not to a playlist of its own.
    public var isWatchLater: Bool
    public var videos: [Video]

    public init(id: String, name: String, description: String = "", createdAt: Date? = nil,
                isWatchLater: Bool = false, videos: [Video]) {
        self.id = id
        self.name = name
        self.description = description
        self.createdAt = createdAt
        self.isWatchLater = isWatchLater
        self.videos = videos
    }
}

/// How much an import added.
public struct ImportSummary: Sendable, Equatable {
    public var subscriptions = 0
    public var history = 0
    public var liked = 0
    public var watchLater = 0
    /// Playlists made or added to, and the videos they gained.
    public var playlists = 0
    public var playlistVideos = 0
    public var searches = 0
    public var removedAds = 0
    /// Watched videos that didn't fit, because the Mac keeps the newest `LibraryData.maxHistory`.
    public var historyLeftOut = 0
    public var music = 0

    public init() {}

    public var message: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String? {
            n > 0 ? "\(n) \(n == 1 ? one : many)" : nil
        }
        let added = [
            count(subscriptions, "subscription", "subscriptions"),
            count(history, "video in your watch history", "videos in your watch history"),
            count(liked, "liked video", "liked videos"),
            count(watchLater, "video in Watch Later", "videos in Watch Later"),
            playlists > 0 ? "\(playlists) \(playlists == 1 ? "playlist" : "playlists") with \(playlistVideos) videos" : nil,
            count(searches, "past search", "past searches"),
        ].compactMap { $0 }
        var lines = [added.isEmpty ? "Nothing new: what's in the file is already here." : "Added \(added.formatted())."]
        if let ads = count(removedAds, "advert", "adverts") {
            lines.append("Removed \(ads) that an earlier import had saved as watched.")
        }
        if let left = count(historyLeftOut, "older watched video", "older watched videos") {
            lines.append("Left out \(left): the history holds \(LibraryData.maxHistory).")
        }
        if let left = count(music, "music item", "music items") {
            lines.append("Left out \(left): Flow Mac has no music yet.")
        }
        return lines.joined(separator: "\n")
    }
}

extension LibraryData {
    /// Adds another app's data without replacing anything here, as Android's imports do.
    public mutating func add(_ imported: ImportedData) -> ImportSummary {
        var summary = ImportSummary()
        summary.music = imported.music
        addChannels(imported.channels, &summary)

        // Adverts saved as watched by an earlier import go, unless they were played since.
        let ads = Set(imported.adVideoIds).subtracting(imported.history.map(\.id))
        if !ads.isEmpty {
            let before = history.count
            history.removeAll { ads.contains($0.id) && $0.progress == 0 }
            summary.removedAds = before - history.count
        }

        // A video already in the history stays as it is. Nothing here makes room for older imports.
        var known = Set(history.map(\.id))
        let new = imported.history.sorted { $0.watchedAt > $1.watchedAt }.filter { known.insert($0.id).inserted }
        let fitting = new.prefix(max(0, Self.maxHistory - history.count))
        summary.history = fitting.count
        summary.historyLeftOut = new.count - fitting.count
        if !fitting.isEmpty {
            history = (history + fitting).sorted { $0.watchedAt > $1.watchedAt }
        }

        // A video you already like or dislike is left alone.
        var judged = Set(liked.map(\.id) + dislikedVideoIds)
        let likes = imported.liked.filter { judged.insert($0.id).inserted }
        liked += likes
        summary.liked = likes.count

        addPlaylists(imported.playlists, &summary)
        return summary
    }

    private mutating func addChannels(_ channels: [Channel], _ summary: inout ImportSummary) {
        var new: [Channel] = []
        for channel in channels {
            if let index = subscriptions.firstIndex(where: { $0.id == channel.id }) {
                if subscriptions[index].thumbnailURL == nil { subscriptions[index].thumbnailURL = channel.thumbnailURL }
            } else if !new.contains(where: { $0.id == channel.id }) {
                new.append(channel)
            }
        }
        subscriptions.insert(contentsOf: new, at: 0)
        summary.subscriptions = new.count
    }

    private mutating func addPlaylists(_ imported: [ImportedPlaylist], _ summary: inout ImportSummary) {
        // Oldest first, so the newest ends up at the front.
        let now = Date.now
        for playlist in imported.sorted(by: { ($0.createdAt ?? now) < ($1.createdAt ?? now) }) {
            func missing(from list: [Video]) -> [Video] {
                var known = Set(list.map(\.id))
                return playlist.videos.filter { known.insert($0.id).inserted }
            }
            if playlist.isWatchLater {
                let new = missing(from: watchLater)
                watchLater += new
                summary.watchLater += new.count
            } else if let index = userPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                let new = missing(from: userPlaylists[index].videos)
                userPlaylists[index].videos += new
                if !new.isEmpty {
                    summary.playlists += 1
                    summary.playlistVideos += new.count
                }
            } else {
                var made = UserPlaylist(id: playlist.id, name: playlist.name, videos: missing(from: []),
                                        createdAt: playlist.createdAt ?? now)
                made.description = playlist.description.isEmpty ? nil : playlist.description
                userPlaylists.insert(made, at: 0)
                summary.playlists += 1
                summary.playlistVideos += made.videos.count
            }
        }
    }
}

/// What YouTube says about a video that was saved as little more than its id.
public struct MissingVideoDetails: Sendable, Equatable {
    public var title: String
    public var channelName: String
    public var channelId: String
    public var duration: TimeInterval
    public var viewCount: Int
    public var thumbnailURL: URL?

    public init(title: String, channelName: String, channelId: String, duration: TimeInterval = 0,
                viewCount: Int = 0, thumbnailURL: URL? = nil) {
        self.title = title
        self.channelName = channelName
        self.channelId = channelId
        self.duration = duration
        self.viewCount = viewCount
        self.thumbnailURL = thumbnailURL
    }
}

extension LibraryData {
    /// Fills the blanks in every copy of these videos in Watch Later, likes and your playlists.
    public mutating func fillIn(_ found: [String: MissingVideoDetails]) {
        func filled(_ videos: [Video]) -> [Video] {
            videos.map { video in
                guard let details = found[video.id] else { return video }
                var video = video
                if video.title.isEmpty { video.title = details.title }
                if video.channelName.isEmpty { video.channelName = details.channelName }
                if video.channelId == nil, !details.channelId.isEmpty { video.channelId = details.channelId }
                if video.duration == nil, details.duration > 0 { video.duration = details.duration }
                if video.viewCount == nil, details.viewCount > 0 { video.viewCount = details.viewCount }
                if video.thumbnailURL == nil { video.thumbnailURL = details.thumbnailURL }
                return video
            }
        }
        watchLater = filled(watchLater)
        liked = filled(liked)
        for index in userPlaylists.indices {
            userPlaylists[index].videos = filled(userPlaylists[index].videos)
        }
    }
}
