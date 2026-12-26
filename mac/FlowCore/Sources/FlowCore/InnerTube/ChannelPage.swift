import Foundation

/// The tabs of a channel page that the app shows.
public enum ChannelTab: String, CaseIterable, Identifiable, Sendable {
    case videos, shorts, playlists

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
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
