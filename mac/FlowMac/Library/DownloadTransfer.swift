import AVFoundation
import FlowCore
import Foundation

/// Android's quality choices for downloading many videos at once.
enum DownloadBatchQuality: String, CaseIterable, Identifiable {
    case SAME_AS_DOWNLOADS, BEST, Q_2160P, Q_1440P, Q_1080P, Q_720P, Q_480P, AUDIO_ONLY

    var id: String { rawValue }

    func label(yourQuality: String) -> String {
        switch self {
        case .SAME_AS_DOWNLOADS: "Your quality (\(yourQuality))"
        case .BEST: "Best"
        case .AUDIO_ONLY: "Audio only"
        default: "\(height)p"
        }
    }

    private var height: Int {
        switch self {
        case .SAME_AS_DOWNLOADS:
            Int((UserDefaults.standard.string(forKey: "defaultDownloadQuality") ?? "720p").dropLast()) ?? 720
        case .BEST: 0
        case .Q_2160P: 2160
        case .Q_1440P: 1440
        case .Q_1080P: 1080
        case .Q_720P: 720
        case .Q_480P: 480
        case .AUDIO_ONLY: 0
        }
    }

    var request: DownloadRequest { DownloadRequest(height: height, audioOnly: self == .AUDIO_ONLY) }
}

/// What was asked for. An itag is one YouTube stream; a height stands in when none was picked.
struct DownloadRequest: Codable, Hashable {
    var height: Int
    var videoItag: Int?
    var audioItag: Int?
    var audioTrackId: String?
    var audioOnly = false
    /// The caption language to save beside the file: "" for none, nil to follow the setting.
    var subtitle: String?
    var subtitleAutomatic = false
    var subtitleTranslated = false
}

/// The finished files of one download.
struct DownloadedFiles: Sendable {
    var file: URL
    var subtitle: URL?
    var quality: String
}

/// The links of one download, shared by its pieces so one refresh serves them all.
private actor DownloadLink {
    let videoId: String
    let itag: Int
    let trackId: String?
    private(set) var url: URL
    private(set) var agent: String

    init(videoId: String, stream: DownloadStream, agent: String) {
        self.videoId = videoId
        itag = stream.itag
        trackId = stream.trackId
        url = stream.url
        self.agent = agent
    }

    /// The same itag is the same file, so the bytes already saved still fit.
    func refresh(newVisitor: Bool) async {
        if newVisitor { SharedEngine.resetVisitor() }
        guard let choices = try? await SharedEngine.downloadChoices(videoId: videoId) else { return }
        let streams = choices.formats.map(\.stream) + choices.audios.map(\.stream) + [choices.muxed].compactMap { $0 }
        if let fresh = streams.first(where: { $0.itag == itag && $0.trackId == trackId }) {
            url = fresh.url
            agent = choices.userAgent
        }
    }
}

/// Fetches one download into `scratch`, joins it and moves it into the download folder.
/// What `scratch` already holds is kept, which is how a paused download carries on.
enum DownloadTransfer {
    static func run(
        video: Video, request: DownloadRequest, scratch: URL, folder: URL, pieces: Int,
        progress: @escaping @Sendable (Double) -> Void,
        finishing: @escaping @Sendable () -> Void
    ) async throws -> DownloadedFiles {
        let choices = try await SharedEngine.downloadChoices(videoId: video.id)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

        let picture = request.audioOnly ? nil
            : choices.formats.first { $0.stream.itag == request.videoItag } ?? choices.video(preferredHeight: request.height)
        let sound = choices.audios.first { $0.itag == request.audioItag && $0.trackId == request.audioTrackId }
            ?? choices.defaultAudio
        let title = choices.title.isEmpty ? video.title : choices.title

        func save(_ source: URL, as ext: String) throws -> URL {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let taken = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            let target = folder.appendingPathComponent(
                DownloadRules.fileName(title: title, fallback: video.id, extension: ext, taken: taken))
            try FileManager.default.moveItem(at: source, to: target)
            return target
        }

        func fetch(_ stream: DownloadStream, to name: String, share: ClosedRange<Double>) async throws -> URL {
            let file = scratch.appendingPathComponent(name)
            let link = DownloadLink(videoId: video.id, stream: stream, agent: choices.userAgent)
            try await download(link, to: file, pieces: pieces) {
                progress(share.lowerBound + $0 * (share.upperBound - share.lowerBound))
            }
            return file
        }

        let file: URL
        let quality: String
        if request.audioOnly {
            guard let sound else { throw InnerTubeError.noPlayableStream }
            let raw = try await fetch(sound.stream, to: "audio-\(sound.itag).m4a", share: 0...1)
            finishing()
            let joined = scratch.appendingPathComponent("joined.m4a")
            try await repackage(audio: raw, into: joined)
            file = try save(joined, as: "m4a")
            quality = "\(sound.format) \(sound.kbps) kbps"
        } else if let picture, let sound {
            // The file names carry the itag, so a different choice never continues an old file.
            let videoFile = try await fetch(picture.stream, to: "video-\(picture.stream.itag).mp4", share: 0...0.9)
            let audioFile = try await fetch(sound.stream, to: "audio-\(sound.itag).m4a", share: 0.9...1)
            finishing()
            let joined = scratch.appendingPathComponent("joined.mp4")
            try await join(video: videoFile, audio: audioFile, into: joined, length: choices.duration)
            file = try save(joined, as: "mp4")
            quality = picture.label
        } else if let muxed = choices.muxed {
            let raw = try await fetch(muxed, to: "muxed-\(muxed.itag).mp4", share: 0...1)
            file = try save(raw, as: "mp4")
            quality = ""
        } else {
            throw InnerTubeError.noPlayableStream
        }
        let subtitle = await saveSubtitle(request, choices: choices, beside: file)
        try? FileManager.default.removeItem(at: scratch)
        return DownloadedFiles(file: file, subtitle: subtitle, quality: quality)
    }

    /// Downloads in 8 MB ranges, `pieces` at a time, appending them in order. YouTube sometimes
    /// refuses a URL partway through (403), so a failed range gets fresh links and carries on.
    private static func download(
        _ link: DownloadLink, to file: URL, pieces: Int, progress: @Sendable (Double) -> Void
    ) async throws {
        let chunk = 8 * 1024 * 1024
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var offset = Int(try handle.seekToEnd())
        var total: Int?

        while total == nil || offset < total! {
            try Task.checkCancellation()
            // The first request goes alone: its answer says how long the file is.
            let ranges: [Int] = if let total {
                (0..<max(pieces, 1)).map { offset + $0 * chunk }.filter { $0 < total }
            } else {
                [offset]
            }
            let answers = try await withThrowingTaskGroup(of: (Int, Data, Int?, Bool).self) { group in
                for start in ranges {
                    group.addTask { try await fetchRange(link, from: start, length: chunk) }
                }
                var all: [(Int, Data, Int?, Bool)] = []
                for try await answer in group { all.append(answer) }
                return all.sorted { $0.0 < $1.0 }
            }
            for (start, data, size, whole) in answers {
                if whole {
                    // The server ignored the range and sent everything.
                    try handle.truncate(atOffset: 0)
                    try handle.write(contentsOf: data)
                    return progress(1)
                }
                if let size { total = size }
                guard start == offset, !data.isEmpty else { break }
                try handle.write(contentsOf: data)
                offset += data.count
            }
            if answers.allSatisfy({ $0.1.isEmpty }) { break }
            if let total { progress(min(1, Double(offset) / Double(max(total, 1)))) }
        }
        if let total, offset < total { throw InnerTubeError.noPlayableStream }
    }

    /// (start, bytes, file length, whether this is the whole file).
    private static func fetchRange(_ link: DownloadLink, from start: Int, length: Int) async throws -> (Int, Data, Int?, Bool) {
        var failures = 0
        while true {
            try Task.checkCancellation()
            var request = URLRequest(url: await link.url, timeoutInterval: 30)
            request.setValue(await link.agent, forHTTPHeaderField: "User-Agent")
            request.setValue("bytes=\(start)-\(start + length - 1)", forHTTPHeaderField: "Range")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let http = response as? HTTPURLResponse
                switch http?.statusCode {
                case 206:
                    // "Content-Range: bytes 0-8388607/123456789"
                    let size = http?.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int($0) }
                    return (start, data, size, false)
                case 200:
                    return (start, data, data.count, true)
                case 416 where start > 0:
                    // Nothing past what's saved: it was already complete.
                    return (start, Data(), start, false)
                default:
                    throw InnerTubeError.http(status: http?.statusCode ?? 0)
                }
            } catch {
                try Task.checkCancellation()
                failures += 1
                guard failures <= 4 else { throw error }
                try await Task.sleep(for: .seconds(failures))
                await link.refresh(newVisitor: failures > 1)
            }
        }
    }

    /// Lays the picture and the sound on one timeline and saves them as one MP4, copying
    /// the streams as they are (no re-encoding, so it takes seconds).
    private static func join(video videoFile: URL, audio audioFile: URL, into target: URL, length: TimeInterval) async throws {
        let videoAsset = AVURLAsset(url: videoFile)
        let audioAsset = AVURLAsset(url: audioFile)
        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first else {
            throw InnerTubeError.noPlayableStream
        }
        // AVFoundation reads these fragmented files' picture length as double the real one, so
        // cap both tracks at the sound's length (accurate) and at the length YouTube gave.
        var duration = try await audioAsset.load(.duration)
        if length > 0 { duration = min(duration, CMTime(seconds: length, preferredTimescale: 600)) }
        let range = CMTimeRange(start: .zero, duration: duration)
        let composition = AVMutableComposition()
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        try await export(composition, to: target, as: .mp4)
    }

    /// YouTube's sound file is in fragments; this writes it as an ordinary M4A.
    private static func repackage(audio file: URL, into target: URL) async throws {
        try await export(AVURLAsset(url: file), to: target, as: .m4a)
    }

    private static func export(_ asset: AVAsset, to target: URL, as type: AVFileType) async throws {
        try? FileManager.default.removeItem(at: target)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw InnerTubeError.noPlayableStream
        }
        try await session.export(to: target, as: type)
    }

    // MARK: Subtitles

    /// Saves the chosen captions as an SRT file named after the download. A missing track or a
    /// failed fetch leaves the download without one.
    private static func saveSubtitle(_ request: DownloadRequest, choices: DownloadChoices, beside file: URL) async -> URL? {
        let track: CaptionTrack?
        if let language = request.subtitle {
            guard !language.isEmpty else { return nil }
            if request.subtitleTranslated {
                track = CaptionParser.translation(of: choices.captions, offered: choices.captionTranslationLanguages, into: language)
            } else {
                track = choices.captions.first { $0.languageCode == language && $0.isAutomatic == request.subtitleAutomatic }
                    ?? CaptionParser.bestMatch(in: choices.captions, language: language)
            }
        } else {
            // Android's "Subtitle file" setting, for downloads made without the sheet.
            guard UserDefaults.standard.bool(forKey: "downloadSubtitleFile") else { return nil }
            let preferred = UserDefaults.standard.string(forKey: "preferredSubtitleLanguage") ?? "none"
            track = preferred == "none" || preferred.isEmpty
                ? choices.captions.first { !$0.isAutomatic } ?? choices.captions.first
                : CaptionParser.bestMatch(in: choices.captions, language: preferred)
        }
        guard let track else { return nil }
        var fetch = URLRequest(url: track.jsonURL)
        fetch.setValue(choices.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: fetch) else { return nil }
        let cues = CaptionParser.cues(from: data, automatic: track.isAutomatic)
        guard !cues.isEmpty else { return nil }
        let text = cues.enumerated().map { index, cue in
            "\(index + 1)\n\(srtTime(cue.start)) --> \(srtTime(cue.end))\n\(cue.text)\n"
        }.joined(separator: "\n")
        let target = file.deletingPathExtension().appendingPathExtension("\(track.languageCode).srt")
        return (try? text.write(to: target, atomically: false, encoding: .utf8)) == nil ? nil : target
    }

    private static func srtTime(_ seconds: Double) -> String {
        let ms = Int((seconds * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}
