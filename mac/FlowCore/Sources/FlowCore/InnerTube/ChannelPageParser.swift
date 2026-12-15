import Foundation

/// The tabs of a channel page that the app shows.
public enum ChannelTab: String, CaseIterable, Identifiable, Sendable {
    case videos, shorts, playlists

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    /// Protobuf-encoded tab selectors, copied from the Android app's ChannelPage.kt.
    var params: String {
        switch self {
        case .videos: "EgZ2aWRlb3PyBgQKAjoA"
        case .shorts: "EgZzaG9ydHPyBgUKA5oBAA=="
        case .playlists: "EglwbGF5bGlzdHPyBgoKCEIGCgIQaCIA"
        }
    }
}

/// One tab of a channel page, plus the channel's header details.
public struct ChannelPage: Sendable {
    public var channel: Channel
    public var videos: [Video] = []
    public var shorts: [Video] = []
    public var playlists: [Playlist] = []
    /// Token for the next page, if there is one.
    public var continuation: String?

    public init(channel: Channel, videos: [Video] = [], shorts: [Video] = [], playlists: [Playlist] = [], continuation: String? = nil) {
        self.channel = channel
        self.videos = videos
        self.shorts = shorts
        self.playlists = playlists
        self.continuation = continuation
    }
}

/// A page of a playlist.
public struct PlaylistPage: Sendable {
    public var playlist: Playlist
    public var videos: [Video]
    public var continuation: String?

    public init(playlist: Playlist, videos: [Video], continuation: String?) {
        self.playlist = playlist
        self.videos = videos
        self.continuation = continuation
    }
}

/// Reads a channel page (WEB `browse` with the channel id and a tab's params).
enum ChannelPageParser {
    static func parse(_ json: JSON, channelId: String, tab: ChannelTab, knownName: String? = nil) -> ChannelPage {
        let metadata = json["metadata"]?["channelMetadataRenderer"]
        let header = json["header"]
        let name = metadata?["title"]?.string
            ?? header?.all("pageHeaderViewModel").first?["title"]?.all("content").first?.string
            ?? knownName
            ?? ""
        let avatar = SearchParser.bestThumbnail(metadata?["avatar"])
            ?? SearchParser.largestSource(header?.all("avatarViewModel").first?.all("sources").first)
        let subscriberText = header?.all("content").compactMap(\.string)
            .first { $0.localizedCaseInsensitiveContains("subscriber") }

        var page = ChannelPage(channel: Channel(id: channelId, name: name, thumbnailURL: avatar,
                                                subscriberText: subscriberText))
        // A first page puts items under "contents"; later pages under "onResponseReceivedActions".
        let contents = json["contents"] ?? json["onResponseReceivedActions"] ?? .null
        switch tab {
        case .videos:
            page.videos = SearchParser.unique(contents.all("videoRenderer").compactMap(SearchParser.video(from:))
                + contents.all("lockupViewModel").compactMap(RelatedParser.lockupVideo(from:)))
                .map { video in
                    var video = video
                    // It's the channel's own page, so every video is theirs.
                    if !name.isEmpty { video.channelName = name }
                    video.channelId = channelId
                    return video
                }
        case .shorts:
            page.shorts = SearchParser.shorts(from: contents).map { short in
                var short = short
                short.channelName = name
                short.channelId = channelId
                return short
            }
        case .playlists:
            page.playlists = SearchParser.unique(
                contents.all("gridPlaylistRenderer").compactMap(SearchParser.playlist(from:))
                    + contents.all("playlistRenderer").compactMap(SearchParser.playlist(from:))
                    + contents.all("lockupViewModel").compactMap(SearchParser.lockupPlaylist(from:))
            ).map { playlist in
                var playlist = playlist
                if playlist.channelName.isEmpty { playlist.channelName = name }
                return playlist
            }
        }
        return page
    }
}
