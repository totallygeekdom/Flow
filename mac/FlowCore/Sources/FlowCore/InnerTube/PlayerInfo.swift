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

enum PlayerParser {
    static func info(from json: JSON) throws -> PlayerInfo {
        let status = json["playabilityStatus"]?["status"]?.string ?? "UNKNOWN"
        guard status == "OK" else {
            let reason = json["playabilityStatus"]?["reason"]?.string
                ?? json["playabilityStatus"]?["messages"]?[0]?.string
                ?? "This video can't be played (\(status))."
            throw InnerTubeError.unplayable(reason: reason)
        }

        let details = json["videoDetails"] ?? .null
        let streaming = json["streamingData"] ?? .null
        let id = details["videoId"]?.string ?? ""
        let video = Video(
            id: id,
            title: details["title"]?.string ?? "",
            channelName: details["author"]?.string ?? "",
            channelId: details["channelId"]?.string,
            duration: details["lengthSeconds"]?.int.map(TimeInterval.init),
            viewCount: details["viewCount"]?.int,
            thumbnailURL: SearchParser.bestThumbnail(details["thumbnail"])
        )
        return PlayerInfo(
            video: video,
            description: details["shortDescription"]?.string ?? "",
            isLive: details["isLive"]?.bool ?? false,
            hlsManifestURL: streaming["hlsManifestUrl"]?.string.flatMap(URL.init(string:)),
            muxedFormats: streaming["formats"]?.array.compactMap(format(from:)) ?? [],
            adaptiveFormats: streaming["adaptiveFormats"]?.array.compactMap(format(from:)) ?? [],
            captionTracks: CaptionParser.tracks(from: json),
            captionTranslationLanguages: CaptionParser.translationLanguages(from: json)
        )
    }

    /// Formats without a plain `url` need signature decoding, which the
    /// VISIONOS client avoids. We skip them rather than port the decipherer.
    static func format(from json: JSON) -> StreamFormat? {
        guard let itag = json["itag"]?.int,
              let urlString = json["url"]?.string,
              let url = URL(string: urlString),
              let mimeType = json["mimeType"]?.string else { return nil }
        return StreamFormat(
            itag: itag,
            url: url,
            mimeType: mimeType,
            bitrate: json["bitrate"]?.int ?? 0,
            width: json["width"]?.int,
            height: json["height"]?.int,
            qualityLabel: json["qualityLabel"]?.string,
            isDefaultAudioTrack: json["audioTrack"]?["audioIsDefault"]?.bool ?? true
        )
    }
}
