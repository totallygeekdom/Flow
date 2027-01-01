import Foundation

/// A YouTube channel, as stored in your subscriptions.
public struct Channel: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var name: String
    public var thumbnailURL: URL?
    /// e.g. "1.2M subscribers". Only known from search results.
    public var subscriberText: String?

    public init(id: String, name: String, thumbnailURL: URL? = nil, subscriberText: String? = nil) {
        self.id = id
        self.name = name
        self.thumbnailURL = thumbnailURL
        self.subscriberText = subscriberText
    }
}

/// A YouTube playlist.
public struct Playlist: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var title: String
    public var channelName: String
    public var videoCount: Int?
    public var thumbnailURL: URL?
    /// When you saved it to your library.
    public var savedAt: Date?

    public init(id: String, title: String, channelName: String = "", videoCount: Int? = nil, thumbnailURL: URL? = nil) {
        self.id = id
        self.title = title
        self.channelName = channelName
        self.videoCount = videoCount
        self.thumbnailURL = thumbnailURL
    }
}

/// Everything a search can return, grouped by kind.
/// One heading of search's filter menu (Upload date, Type, Duration, Sort by).
public struct SearchFilterGroup: Hashable, Sendable {
    public var title: String
    public var options: [SearchFilterOption]

    public init(title: String, options: [SearchFilterOption]) {
        self.title = title
        self.options = options
    }
}

/// `params` is the search token that applies this option on top of the ones already chosen.
public struct SearchFilterOption: Hashable, Sendable {
    public var label: String
    public var params: String
    public var isSelected: Bool

    public init(label: String, params: String, isSelected: Bool) {
        self.label = label
        self.params = params
        self.isSelected = isSelected
    }
}

public struct SearchResults: Sendable, Equatable {
    public var channels: [Channel] = []
    public var shorts: [Video] = []
    public var playlists: [Playlist] = []
    public var videos: [Video] = []
    /// The filter menu, from the shared engine's first page.
    public var filterGroups: [SearchFilterGroup] = []

    public init(channels: [Channel] = [], shorts: [Video] = [], playlists: [Playlist] = [], videos: [Video] = [],
                filterGroups: [SearchFilterGroup] = []) {
        self.filterGroups = filterGroups
        self.channels = channels
        self.shorts = shorts
        self.playlists = playlists
        self.videos = videos
    }

    /// Token for the next page of results, if there is one.
    public var continuation: String?

    public var isEmpty: Bool { channels.isEmpty && shorts.isEmpty && playlists.isEmpty && videos.isEmpty }

    /// Adds a later page, skipping anything already shown.
    public mutating func append(_ more: SearchResults) {
        channels = PageHelpers.unique(channels + more.channels)
        shorts = PageHelpers.unique(shorts + more.shorts)
        playlists = PageHelpers.unique(playlists + more.playlists)
        videos = PageHelpers.unique(videos + more.videos)
        continuation = more.continuation
    }
}

/// One video in your watch history.
public struct HistoryEntry: Identifiable, Hashable, Sendable, Codable {
    public var id: String { video.id }
    public var video: Video
    public var watchedAt: Date
    /// How much of the video you watched, from 0 to 1.
    public var progress: Double
    /// Where you stopped, in seconds, for resuming. Optional so older files still load.
    public var position: Double?

    public init(video: Video, watchedAt: Date = .now, progress: Double = 0) {
        self.video = video
        self.watchedAt = watchedAt
        self.progress = progress
    }
}

/// A playlist you made on this Mac, with its videos in order.
public struct UserPlaylist: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public var name: String
    public var videos: [Video]
    public var createdAt: Date
    public var description: String?
    /// A cover you chose: a video's picture, or an image file copied into Flow. Nil is the first video's.
    public var customCover: URL?

    public var coverURL: URL? { customCover ?? videos.first?.thumbnailURL }

    public init(id: String = UUID().uuidString, name: String, videos: [Video] = [], createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.videos = videos
        self.createdAt = createdAt
    }

    public func contains(_ videoId: String) -> Bool { videos.contains { $0.id == videoId } }
}

/// Everything the library saves: subscriptions and watch history.
public struct LibraryData: Codable, Sendable, Equatable {
    public var subscriptions: [Channel] = []
    /// Your own notes on videos, by video id.
    public var videoNotes: [String: String] = [:]
    /// Your own notes on channels, by channel id.
    public var channelNotes: [String: String] = [:]
    /// What the Notes page shows about each note, by `Note.key`.
    public var noteInfo: [String: NoteInfo] = [:]
    /// Comments kept with the thumb, newest save first.
    public var savedComments: [SavedComment] = []
    /// Newest first.
    public var history: [HistoryEntry] = []
    /// Videos you liked, newest first. Kept on this Mac; Flow uses no Google account.
    public var liked: [Video] = []
    public var watchLater: [Video] = []
    /// Playlists you saved to your library.
    public var savedPlaylists: [Playlist] = []
    /// Playlists you made yourself.
    public var userPlaylists: [UserPlaylist] = []
    /// Channels you blocked: their videos are hidden from Home, Subscriptions and related lists.
    public var blockedChannels: [Channel] = []
    /// Videos YouTube said can't be played (removed, private, region-locked).
    public var unplayableVideoIds: [String] = []
    /// Channels whose Shorts you don't want in the Subscriptions feed.
    public var shortsHiddenChannels: [Channel] = []
    /// Videos you disliked. A video is liked, disliked or neither.
    public var dislikedVideoIds: [String] = []
    /// When you liked each video, by video id. Android sync needs these times.
    public var likedDates: [String: Date] = [:]
    /// When each video was added to Watch Later or a playlist, by `addedKey`.
    public var addedDates: [String: Date] = [:]
    /// When you subscribed to each channel, by channel id.
    public var subscribedDates: [String: Date] = [:]

    public init() {}

    public static func addedKey(_ playlistId: String, _ videoId: String) -> String { "\(playlistId)|\(videoId)" }

    public mutating func markUnplayable(_ videoId: String) {
        if !unplayableVideoIds.contains(videoId) { unplayableVideoIds.append(videoId) }
    }

    /// A video that played after all (a premiere that has started, a region change).
    public mutating func markPlayable(_ videoId: String) {
        unplayableVideoIds.removeAll { $0 == videoId }
    }

    public func hidesShorts(from channelId: String?) -> Bool {
        guard let channelId else { return false }
        return shortsHiddenChannels.contains { $0.id == channelId }
    }

    public mutating func setShortsHidden(_ hidden: Bool, for channel: Channel) {
        shortsHiddenChannels.removeAll { $0.id == channel.id }
        if hidden { shortsHiddenChannels.append(channel) }
    }

    public func isBlocked(_ channelId: String?) -> Bool {
        guard let channelId else { return false }
        return blockedChannels.contains { $0.id == channelId }
    }

    public mutating func blockChannel(_ channel: Channel) {
        guard !isBlocked(channel.id) else { return }
        blockedChannels.append(channel)
    }

    public mutating func unblockChannel(_ id: String) {
        blockedChannels.removeAll { $0.id == id }
    }

    /// Reads every field if present, so files saved by older versions still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        subscriptions = try container.decodeIfPresent([Channel].self, forKey: .subscriptions) ?? []
        history = try container.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? []
        liked = try container.decodeIfPresent([Video].self, forKey: .liked) ?? []
        watchLater = try container.decodeIfPresent([Video].self, forKey: .watchLater) ?? []
        savedPlaylists = try container.decodeIfPresent([Playlist].self, forKey: .savedPlaylists) ?? []
        userPlaylists = try container.decodeIfPresent([UserPlaylist].self, forKey: .userPlaylists) ?? []
        blockedChannels = try container.decodeIfPresent([Channel].self, forKey: .blockedChannels) ?? []
        unplayableVideoIds = try container.decodeIfPresent([String].self, forKey: .unplayableVideoIds) ?? []
        shortsHiddenChannels = try container.decodeIfPresent([Channel].self, forKey: .shortsHiddenChannels) ?? []
        dislikedVideoIds = try container.decodeIfPresent([String].self, forKey: .dislikedVideoIds) ?? []
        videoNotes = try container.decodeIfPresent([String: String].self, forKey: .videoNotes) ?? [:]
        likedDates = try container.decodeIfPresent([String: Date].self, forKey: .likedDates) ?? [:]
        addedDates = try container.decodeIfPresent([String: Date].self, forKey: .addedDates) ?? [:]
        subscribedDates = try container.decodeIfPresent([String: Date].self, forKey: .subscribedDates) ?? [:]
        channelNotes = try container.decodeIfPresent([String: String].self, forKey: .channelNotes) ?? [:]
        noteInfo = try container.decodeIfPresent([String: NoteInfo].self, forKey: .noteInfo) ?? [:]
        savedComments = try container.decodeIfPresent([SavedComment].self, forKey: .savedComments) ?? []
    }

    /// Makes an empty playlist and returns its id.
    @discardableResult
    public mutating func createPlaylist(named name: String) -> String {
        let playlist = UserPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        userPlaylists.insert(playlist, at: 0)
        return playlist.id
    }

    public mutating func renamePlaylist(_ id: String, to name: String) {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { userPlaylists[index].name = trimmed }
    }

    /// Android's "Edit playlist": a blank name keeps the old one.
    public mutating func editPlaylist(_ id: String, name: String, description: String) {
        renamePlaylist(id, to: name)
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        userPlaylists[index].description = text.isEmpty ? nil : text
    }

    public mutating func setPlaylistCover(_ id: String, _ cover: URL?) {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        userPlaylists[index].customCover = cover
    }

    /// The custom order of the Library's lists. One `ids` doesn't name keeps its place at the end.
    public mutating func orderPlaylists(_ ids: [String]) {
        let places = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        userPlaylists.sort { places[$0.id] ?? .max < places[$1.id] ?? .max }
    }

    public mutating func orderSavedPlaylists(_ ids: [String]) {
        let places = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        savedPlaylists.sort { places[$0.id] ?? .max < places[$1.id] ?? .max }
    }

    /// Brings a saved playlist's title, owner, count and picture up to date with YouTube's.
    public mutating func refreshSaved(_ playlist: Playlist) {
        guard let index = savedPlaylists.firstIndex(where: { $0.id == playlist.id }) else { return }
        var stored = savedPlaylists[index]
        if !playlist.title.isEmpty { stored.title = playlist.title }
        if !playlist.channelName.isEmpty { stored.channelName = playlist.channelName }
        stored.videoCount = playlist.videoCount ?? stored.videoCount
        stored.thumbnailURL = playlist.thumbnailURL ?? stored.thumbnailURL
        savedPlaylists[index] = stored
    }

    public mutating func deletePlaylist(_ id: String) {
        userPlaylists.removeAll { $0.id == id }
    }

    /// Adds `video` to the end of the playlist, or takes it out if it's already there. Returns true if it's now in.
    @discardableResult
    public mutating func togglePlaylistMembership(_ video: Video, in id: String) -> Bool {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return false }
        if userPlaylists[index].contains(video.id) {
            userPlaylists[index].videos.removeAll { $0.id == video.id }
            return false
        }
        userPlaylists[index].videos.append(video)
        addedDates[Self.addedKey(id, video.id)] = .now
        return true
    }

    public mutating func addToPlaylist(_ videos: [Video], id: String) {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        var known = Set(userPlaylists[index].videos.map(\.id))
        userPlaylists[index].videos += videos.filter { known.insert($0.id).inserted }
    }

    public mutating func removeFromPlaylist(_ videoIds: Set<String>, id: String) {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        userPlaylists[index].videos.removeAll { videoIds.contains($0.id) }
    }

    /// Videos `videoIds` doesn't name keep their places at the end, so none can be lost.
    public mutating func reorderPlaylist(_ id: String, videoIds: [String]) {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return }
        let places = Dictionary(videoIds.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        userPlaylists[index].videos = userPlaylists[index].videos.enumerated()
            .sorted { (places[$0.element.id] ?? videoIds.count + $0.offset) < (places[$1.element.id] ?? videoIds.count + $1.offset) }
            .map(\.element)
    }

    /// Puts a removed entry back where its time says, unless it has been watched again since.
    public mutating func restoreHistory(_ entry: HistoryEntry) {
        guard !history.contains(where: { $0.id == entry.id }) else { return }
        history.insert(entry, at: history.firstIndex { $0.watchedAt < entry.watchedAt } ?? history.count)
    }

    public mutating func clearShortsHistory() {
        history.removeAll { $0.video.isShort == true }
    }

    public static let savedShortsName = "Saved Shorts"

    /// The "Saved Shorts" playlist, which Android Flow also keeps. Made on first use.
    public var savedShortsPlaylist: UserPlaylist? { userPlaylists.first { $0.name == Self.savedShortsName } }

    public func isSavedShort(_ videoId: String) -> Bool { savedShortsPlaylist?.contains(videoId) ?? false }

    /// Saves or unsaves a Short. Returns true if it's now saved.
    @discardableResult
    public mutating func toggleSavedShort(_ video: Video) -> Bool {
        let id = savedShortsPlaylist?.id ?? createPlaylist(named: Self.savedShortsName)
        return togglePlaylistMembership(video, in: id)
    }

    public func isLiked(_ videoId: String) -> Bool { liked.contains { $0.id == videoId } }
    public func isInWatchLater(_ videoId: String) -> Bool { watchLater.contains { $0.id == videoId } }
    public func isSaved(_ playlistId: String) -> Bool { savedPlaylists.contains { $0.id == playlistId } }

    /// In Watch Later or any playlist of yours: what the Save button shows as "Saved".
    public func isVideoSaved(_ videoId: String) -> Bool {
        isInWatchLater(videoId) || userPlaylists.contains { $0.contains(videoId) }
    }

    /// Watched by Android's "Mark as watched when" rule.
    public func isWatched(_ videoId: String) -> Bool {
        guard let entry = history.first(where: { $0.id == videoId }) else { return false }
        return WatchRules.isWatched(fraction: entry.progress, duration: entry.video.duration)
    }

    /// Marks `video` watched to the end, or clears its progress.
    public mutating func setWatched(_ watched: Bool, video: Video) {
        if watched {
            recordWatch(video)
            updateProgress(videoId: video.id, progress: 1, position: video.duration)
        } else if let index = history.firstIndex(where: { $0.id == video.id }) {
            history[index].progress = 0
            history[index].position = nil
        }
    }

    public mutating func setNote(_ text: String, videoId: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        videoNotes[videoId] = trimmed.isEmpty ? nil : trimmed
    }

    public mutating func setChannelNote(_ text: String, channelId: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        channelNotes[channelId] = trimmed.isEmpty ? nil : trimmed
    }

    /// Adds or removes `video` from Liked. Returns true if it's now liked.
    @discardableResult
    public mutating func toggleLike(_ video: Video) -> Bool {
        if isLiked(video.id) { liked.removeAll { $0.id == video.id }; return false }
        dislikedVideoIds.removeAll { $0 == video.id }
        liked.insert(video, at: 0)
        likedDates[video.id] = .now
        return true
    }

    public func isDisliked(_ videoId: String) -> Bool { dislikedVideoIds.contains(videoId) }

    /// Dislikes (removing any like), or takes the dislike back. Returns true if now disliked.
    @discardableResult
    public mutating func toggleDislike(_ videoId: String) -> Bool {
        if isDisliked(videoId) { dislikedVideoIds.removeAll { $0 == videoId }; return false }
        liked.removeAll { $0.id == videoId }
        dislikedVideoIds.append(videoId)
        return true
    }

    @discardableResult
    public mutating func toggleWatchLater(_ video: Video) -> Bool {
        if isInWatchLater(video.id) { watchLater.removeAll { $0.id == video.id }; return false }
        watchLater.insert(video, at: 0)
        addedDates[Self.addedKey(AndroidRecords.watchLaterId, video.id)] = .now
        return true
    }

    public mutating func toggleSaved(_ playlist: Playlist) {
        if isSaved(playlist.id) {
            savedPlaylists.removeAll { $0.id == playlist.id }
        } else {
            var saved = playlist
            saved.savedAt = .now
            savedPlaylists.insert(saved, at: 0)
        }
    }

    public func isSubscribed(_ channelId: String) -> Bool {
        subscriptions.contains { $0.id == channelId }
    }

    /// Adds `video` to the top of the history, or moves it there if already present.
    public mutating func recordWatch(_ video: Video, at date: Date = .now) {
        let previous = history.first { $0.id == video.id }
        history.removeAll { $0.id == video.id }
        var entry = HistoryEntry(video: video, watchedAt: date, progress: previous?.progress ?? 0)
        entry.position = previous?.position
        history.insert(entry, at: 0)
    }

    public mutating func updateProgress(videoId: String, progress: Double, position: Double? = nil) {
        guard let index = history.firstIndex(where: { $0.id == videoId }) else { return }
        history[index].progress = max(history[index].progress, min(max(progress, 0), 1))
        if let position { history[index].position = position }
    }

    /// Where to resume `videoId`: nil if never watched, barely started, or finished.
    public func resumePosition(videoId: String, duration: Double) -> Double? {
        guard let position = history.first(where: { $0.id == videoId })?.position else { return nil }
        return WatchRules.resumePosition(saved: position, duration: duration)
    }
}
