import FlowCore
import Foundation
import FlowShared
import VideoToolbox

/// One stream a download can take. `trackId` tells dubbed sound tracks apart.
struct DownloadStream: Sendable {
    var itag: Int
    var trackId: String?
    var url: URL
}

/// One picture stream in the download sheet.
struct DownloadVideoChoice: Identifiable, Sendable {
    var stream: DownloadStream
    var height: Int
    var label: String
    var badge: String?
    var bytes: Int
    /// Android's codec key, "h264" or "av1" (or "vp9" among those that can't be saved).
    var codec: String
    var codecLabel: String
    var hdr: Bool
    var id: Int { stream.itag }
}

/// One sound stream in the download sheet.
struct DownloadAudioChoice: Identifiable, Hashable, Sendable {
    var itag: Int
    var trackId: String?
    var url: URL
    var format: String
    var kbps: Int
    var language: String?
    var isOriginal: Bool
    var bytes: Int
    var id: String { "\(itag)|\(trackId ?? "")" }
    var stream: DownloadStream { DownloadStream(itag: itag, trackId: trackId, url: url) }
}

/// What a video offers for download, picked by Android's code (SharedDownloadOptions).
struct DownloadChoices: Sendable {
    var title: String
    var channelName: String
    var duration: Double
    /// Stream links only answer the client that was given them.
    var userAgent: String
    /// One per resolution, highest first, in the codec Android would open on.
    var videos: [DownloadVideoChoice]
    /// Every codec of every resolution.
    var formats: [DownloadVideoChoice]
    /// Resolutions YouTube has that this Mac can't save.
    var unsaveable: [DownloadVideoChoice]
    var audios: [DownloadAudioChoice]
    var audioTracks: [DownloadAudioChoice]
    var primaryAudios: [DownloadAudioChoice]
    var defaultAudio: DownloadAudioChoice?
    /// One file with picture and sound, for a video with no separate streams to join.
    var muxed: DownloadStream?
    var captions: [CoreCaptionTrack]
    var captionTranslationLanguages: [String]

    /// The resolution Android would open on: the best one no taller than `preferred`.
    func video(preferredHeight preferred: Int) -> DownloadVideoChoice? {
        if preferred <= 0 { return videos.first }   // the best there is
        return videos.first { $0.height <= preferred } ?? videos.last
    }
}

extension SharedEngine {
    static func downloadChoices(videoId: String) async throws -> DownloadChoices {
        let answer = try await FlowPlayer.shared.player(videoId: videoId)
        if let refusal = answer.refusal { throw InnerTubeError.unplayable(reason: refusal) }
        let options = answer.downloads

        func audio(_ a: SharedDownloadAudio) -> DownloadAudioChoice? {
            guard let url = URL(string: a.url) else { return nil }
            return DownloadAudioChoice(itag: Int(a.itag), trackId: a.trackId, url: url, format: a.format,
                                       kbps: Int(a.kbps), language: a.language, isOriginal: a.isOriginal, bytes: Int(a.bytes))
        }
        let muxed = answer.muxedFormats.max { $0.height < $1.height }
        func picture(_ v: SharedDownloadVideo) -> DownloadVideoChoice? {
            guard let url = URL(string: v.url) else { return nil }
            return DownloadVideoChoice(stream: DownloadStream(itag: Int(v.itag), trackId: nil, url: url),
                                       height: Int(v.height), label: v.label, badge: v.badge, bytes: Int(v.bytes),
                                       codec: v.codec, codecLabel: v.codecLabel, hdr: v.hdr)
        }
        let av1 = DownloadCodec.playsAV1
        return DownloadChoices(
            title: answer.title,
            channelName: answer.channelName,
            duration: Double(answer.lengthSeconds),
            userAgent: answer.userAgent,
            videos: options.videos(av1: av1, preferredCodec: DownloadCodec.preferredKey).compactMap(picture),
            formats: options.videoFormats(av1: av1).compactMap(picture),
            unsaveable: options.unsaveable(av1: av1).compactMap(picture),
            audios: options.audios.compactMap(audio),
            audioTracks: options.audioTracks.compactMap(audio),
            primaryAudios: options.primaryAudios(preferredLanguage: nil).compactMap(audio),
            defaultAudio: options.defaultAudio(preferredLanguage: nil).flatMap(audio),
            muxed: muxed.flatMap { m in URL(string: m.url).map { DownloadStream(itag: Int(m.itag), trackId: nil, url: $0) } },
            captions: answer.captionTracks.compactMap { track in
                guard let url = URL(string: track.baseUrl) else { return nil }
                var caption = CoreCaptionTrack(languageCode: track.languageCode, name: track.name,
                                               baseURL: url, isAutomatic: track.isAutomatic)
                caption.isTranslatable = track.isTranslatable
                return caption
            },
            captionTranslationLanguages: answer.captionTranslationLanguages
        )
    }
}

/// Android's "Default Download Codec", stored under its labels.
enum DownloadCodec {
    static let key = "defaultDownloadCodec"
    /// An AV1 picture is only worth saving where the Mac has a decoder for it (M3 and later).
    static let playsAV1 = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)

    /// Nil for Auto, and for VP9, which can't be saved here.
    static var preferredKey: String? {
        switch UserDefaults.standard.string(forKey: key) {
        case "H.264": "h264"
        case "AV1": "av1"
        default: nil
        }
    }
}

/// Android's queue plan and file names.
enum DownloadRules {
    static func toStart(queue: [(id: String, state: String)], running: Set<String>, limit: Int, held: Set<String>) -> [String] {
        SharedDownloadQueue.shared.toStart(ids: queue.map(\.id), states: queue.map(\.state),
                                           running: running, limit: Int32(limit), held: held)
    }

    static func fileName(title: String, fallback: String, extension ext: String, taken: [String]) -> String {
        SharedDownloadFiles.shared.fileName(title: title, fallback: fallback, extension: ext, taken: taken)
    }
}

/// Android's waits for a download held back by the network or a full disk: 30 seconds, doubling,
/// giving up after a day.
@MainActor
final class DownloadRetryWaits {
    private let shared = DownloadWaits()

    /// False when it has waited long enough and should fail instead.
    func hold(_ id: String, forStorage: Bool) -> Bool {
        shared.hold(videoId: id, reason: forStorage ? .storage : .network) != nil
    }

    func clear(_ id: String) { shared.clear(videoId: id) }
    var held: Set<String> { shared.held() }
    var nextRetry: Swift.Duration? { shared.nextRetryInMs().map { .milliseconds($0.int64Value) } }
}
