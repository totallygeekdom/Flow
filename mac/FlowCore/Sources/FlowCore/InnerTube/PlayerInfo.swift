import Foundation

/// One downloadable stream YouTube offers for a video.
public struct StreamFormat: Sendable, Hashable {
    public let itag: Int
    public let url: URL
    public let mimeType: String
    public let bitrate: Int
    public let width: Int?
    public let height: Int?
    public let qualityLabel: String?
    /// For dubbed videos: whether this is the original-language audio track.
    public let isDefaultAudioTrack: Bool
    /// Frames per second, for video.
    public var fps: Int?

    public init(itag: Int, url: URL, mimeType: String, bitrate: Int, width: Int?, height: Int?,
                qualityLabel: String?, isDefaultAudioTrack: Bool) {
        self.itag = itag
        self.url = url
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.width = width
        self.height = height
        self.qualityLabel = qualityLabel
        self.isDefaultAudioTrack = isDefaultAudioTrack
    }

    public var isVideo: Bool { mimeType.hasPrefix("video/") }
    public var isAudio: Bool { mimeType.hasPrefix("audio/") }

    /// Whether AVFoundation can play this without extra decoders:
    /// MP4 containers with H.264 video or AAC audio.
    public var isAVFoundationCompatible: Bool {
        if mimeType.hasPrefix("video/mp4") { return mimeType.contains("avc1") }
        if mimeType.hasPrefix("audio/mp4") { return mimeType.contains("mp4a") }
        return false
    }
}

/// What the app should hand to AVPlayer.
public enum PlaybackSource: Sendable, Equatable {
    /// An HLS playlist. AVPlayer's native format: adaptive quality, best option.
    case hls(URL)
    /// Separate video and audio files that the player plays in sync.
    case separate(video: StreamFormat, audio: StreamFormat)
    /// One file with both video and audio (usually 360p).
    case muxed(StreamFormat)
}

/// The parts of a player response the app uses.
public struct PlayerInfo: Sendable {
    public var video: Video
    public var description: String
    public var isLive: Bool
    public var hlsManifestURL: URL?
    public var muxedFormats: [StreamFormat]
    public var adaptiveFormats: [StreamFormat]
    /// Subtitle tracks, when the video has any and the response lists them.
    public var captionTracks: [CaptionTrack] = []
    public var captionTranslationLanguages: [String] = []
    /// The stream URLs have to be fetched with the user agent of the client that was given them.
    public var userAgent = ""
    /// YouTube's description of the preview pictures shown while seeking.
    public var storyboardSpec: String?

    public init(video: Video, description: String, isLive: Bool, hlsManifestURL: URL?,
                muxedFormats: [StreamFormat], adaptiveFormats: [StreamFormat],
                captionTracks: [CaptionTrack] = [], captionTranslationLanguages: [String] = []) {
        self.video = video
        self.description = description
        self.isLive = isLive
        self.hlsManifestURL = hlsManifestURL
        self.muxedFormats = muxedFormats
        self.adaptiveFormats = adaptiveFormats
        self.captionTracks = captionTracks
        self.captionTranslationLanguages = captionTranslationLanguages
    }

    /// Chooses what to play, preferring HLS, then the best separate streams
    /// at or below `maxHeight`, then a muxed file.
    public func bestSource(maxHeight: Int = 1080) -> PlaybackSource? {
        if let hlsManifestURL { return .hls(hlsManifestURL) }

        let videos = adaptiveFormats.filter { $0.isVideo && $0.isAVFoundationCompatible }
        let audios = adaptiveFormats.filter { $0.isAudio && $0.isAVFoundationCompatible }
        let fitting = videos.filter { ($0.height ?? 0) <= maxHeight }
        let bestVideo = (fitting.isEmpty ? videos : fitting).max {
            (($0.height ?? 0), $0.bitrate) < (($1.height ?? 0), $1.bitrate)
        }
        let defaultAudios = audios.filter(\.isDefaultAudioTrack)
        let bestAudio = (defaultAudios.isEmpty ? audios : defaultAudios).max { $0.bitrate < $1.bitrate }
        if let bestVideo, let bestAudio { return .separate(video: bestVideo, audio: bestAudio) }

        return bestMuxed.map(PlaybackSource.muxed)
    }

    /// The highest quality single file with both video and audio.
    public var bestMuxed: StreamFormat? {
        muxedFormats.filter(\.isAVFoundationCompatible).max { ($0.height ?? 0) < ($1.height ?? 0) }
    }
}
