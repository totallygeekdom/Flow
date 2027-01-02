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
    /// Set on dubbed videos, which carry one audio stream per language.
    public var audioTrackID: String?
    public var audioTrackName: String?
    /// The range-compressed ("Stable volume") copy of an audio track.
    public var isStableVolume = false
    /// How far YouTube's loudness data says to turn this audio down, in dB (0 or less).
    public var loudnessGainDb = 0.0
    /// Samples a second and the file's size in bytes, when YouTube says.
    public var sampleRate: Int?
    public var contentLength: Int64?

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

    /// The number in "1080p", as in the shared engine's FlowHls: the short side of the picture,
    /// or what a wide picture's length stands for.
    public var qualityClass: Int? {
        guard let height else { return nil }
        guard let width else { return height }
        return max(min(width, height), Int((Double(max(width, height)) * 9 / 16).rounded()))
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

public struct AudioTrackChoice: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var isDefault: Bool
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
    /// Android's "Data use by quality": the bytes the whole video takes at each height, highest first.
    public var dataUse: [(height: Int, bytes: Int64)] = []
    /// The track Android turns on by itself for this video.
    public var automaticCaption: URL?
    /// The stream URLs have to be fetched with the user agent of the client that was given them.
    public var userAgent = ""
    /// YouTube's description of the preview pictures shown while seeking.
    public var storyboardSpec: String?
    /// Why YouTube clients asked earlier weren't used, for the log; empty when the first one did.
    public var passedOver = ""
    /// The HLS master playlist's text, once fetched: what the stream really offers.
    public var hlsMaster: String?
    /// The video's own loudness gain in dB, for streams that carry their sound inside (HLS).
    public var loudnessGainDb = 0.0

    public init(video: Video, description: String, isLive: Bool, hlsManifestURL: URL?,
                muxedFormats: [StreamFormat], adaptiveFormats: [StreamFormat],
                captionTracks: [CaptionTrack] = []) {
        self.video = video
        self.description = description
        self.isLive = isLive
        self.hlsManifestURL = hlsManifestURL
        self.muxedFormats = muxedFormats
        self.adaptiveFormats = adaptiveFormats
        self.captionTracks = captionTracks
    }

    /// Android's "Video audio quality".
    public enum AudioQuality: String, Sendable, CaseIterable {
        case auto = "Auto", high = "High", medium = "Medium", low = "Low"

        /// Android's rule (AudioStreamSelector.byQuality): the highest, the one nearest 70 kbps, or the lowest.
        func pick(_ formats: [StreamFormat]) -> StreamFormat? {
            switch self {
            case .auto, .high: formats.max { $0.bitrate < $1.bitrate }
            case .medium: formats.min { abs($0.bitrate - 70_000) < abs($1.bitrate - 70_000) }
            case .low: formats.min { $0.bitrate < $1.bitrate }
            }
        }
    }

    /// Chooses what to play, preferring HLS, then the best separate streams
    /// at or below `maxHeight`, then a muxed file.
    /// `preferFiles` takes the picture and sound files over the stream where the video has both,
    /// for the equalizer, which can't work on a stream. Live videos stay on the stream.
    public func bestSource(maxHeight: Int = 1080, audioTrack: String? = nil, stableVolume: Bool = false,
                           preferFiles: Bool = false, audioQuality: AudioQuality = .high) -> PlaybackSource? {
        // A stream carries its own sound, so a chosen sound quality needs the separate files.
        if let hlsManifestURL, !preferFiles && audioQuality == .high || isLive { return .hls(hlsManifestURL) }

        let videos = adaptiveFormats.filter { $0.isVideo && $0.isAVFoundationCompatible }
        let audios = adaptiveFormats.filter { $0.isAudio && $0.isAVFoundationCompatible }
        let fitting = videos.filter { ($0.qualityClass ?? 0) <= maxHeight }
        let bestVideo = (fitting.isEmpty ? videos : fitting).max {
            (($0.height ?? 0), $0.bitrate) < (($1.height ?? 0), $1.bitrate)
        }
        let chosen = audios.filter { audioTrack != nil && $0.audioTrackID == audioTrack }
        let preferred = chosen.isEmpty ? audios.filter(\.isDefaultAudioTrack) : chosen
        let tracks = preferred.isEmpty ? audios : preferred
        // "Stable volume" takes the compressed copy when the track has one.
        let wanted = tracks.filter { $0.isStableVolume == stableVolume }
        let bestAudio = audioQuality.pick(wanted.isEmpty ? tracks : wanted)
        if let bestVideo, let bestAudio { return .separate(video: bestVideo, audio: bestAudio) }
        if let hlsManifestURL { return .hls(hlsManifestURL) }

        return bestMuxed.map(PlaybackSource.muxed)
    }

    /// The pictures to try, best first, when `picture` won't play: one for each quality under it.
    public func lowerPictures(than picture: StreamFormat) -> [StreamFormat] {
        let lower = adaptiveFormats.filter {
            $0.isVideo && $0.isAVFoundationCompatible && ($0.qualityClass ?? 0) < (picture.qualityClass ?? 0)
        }
        return Dictionary(grouping: lower) { $0.qualityClass ?? 0 }
            .sorted { $0.key > $1.key }
            .compactMap { $0.value.max { $0.bitrate < $1.bitrate } }
    }

    /// The dub to start with for Android's "Preferred audio language" (a code such as "de", or
    /// "original"); nil leaves the video's own.
    public func preferredAudioTrack(language: String) -> String? {
        guard language != "original", !language.isEmpty else { return nil }
        return audioTracks.first { $0.id.hasPrefix("\(language).") || $0.id.hasPrefix("\(language)-") }?.id
    }

    /// The languages a dubbed video can be heard in, the original first. Empty when there's only
    /// one, or when the stream can't be switched (HLS and single files).
    public var audioTracks: [AudioTrackChoice] {
        guard hlsManifestURL == nil else { return [] }
        var seen = Set<String>()
        let found = adaptiveFormats
            .filter { $0.isAudio && $0.isAVFoundationCompatible }
            .sorted { $0.isDefaultAudioTrack && !$1.isDefaultAudioTrack }
            .compactMap { format -> AudioTrackChoice? in
                guard let id = format.audioTrackID, seen.insert(id).inserted else { return nil }
                return AudioTrackChoice(id: id, name: format.audioTrackName ?? id, isDefault: format.isDefaultAudioTrack)
            }
        return found.count > 1 ? found : []
    }

    /// The highest quality single file with both video and audio.
    public var bestMuxed: StreamFormat? {
        muxedFormats.filter(\.isAVFoundationCompatible).max { ($0.height ?? 0) < ($1.height ?? 0) }
    }
}
