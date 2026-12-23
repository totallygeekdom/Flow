import AppKit
import AVFoundation
import FlowCore
import Foundation

/// Saves videos to ~/Downloads/Flow as MP4 files you can keep and play anywhere.
///
/// YouTube serves HD video and sound as two separate files, so a download fetches both
/// (in 8 MB pieces, which YouTube's servers handle without throttling), then joins them
/// into one MP4 without re-encoding.
@MainActor
@Observable
final class DownloadManager {
    struct Item: Identifiable, Codable, Hashable {
        var id: String          // the video id
        var title: String
        var channelName: String
        var path: String
        var date: Date
    }

    enum State: Equatable {
        case preparing
        case downloading(Double)    // 0...1
        case finishing
        case failed(String)
    }

    private struct Saved: Codable { var items: [Item] = [] }

    private(set) var items: [Item]
    private(set) var states: [String: State] = [:]
    private(set) var videos: [String: Video] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private let store = JSONFileStore<Saved>(filename: "downloads.json")

    init() {
        items = store.load()?.items ?? []
    }

    var activeIDs: [String] { states.keys.sorted() }

    func isDownloaded(_ videoId: String) -> Bool {
        items.contains { $0.id == videoId && FileManager.default.fileExists(atPath: $0.path) }
    }

    func start(_ video: Video) {
        guard tasks[video.id] == nil, !isDownloaded(video.id) else { return }
        states[video.id] = .preparing
        videos[video.id] = video
        tasks[video.id] = Task { [weak self] in
            do {
                let url = try await Self.download(video) { fraction in
                    Task { @MainActor in self?.states[video.id] = .downloading(fraction) }
                } finishing: {
                    Task { @MainActor in self?.states[video.id] = .finishing }
                }
                self?.finish(video, at: url)
            } catch is CancellationError {
                self?.clear(video.id)
            } catch {
                self?.states[video.id] = .failed(error.localizedDescription)
                self?.tasks[video.id] = nil
            }
        }
    }

    func retry(_ video: Video) {
        clear(video.id)
        start(video)
    }

    func reveal(_ videoId: String) {
        guard let item = items.first(where: { $0.id == videoId }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    func cancel(_ videoId: String) {
        tasks[videoId]?.cancel()
        clear(videoId)
    }

    /// Takes a finished download out of the list, and its file off the disk.
    func remove(_ item: Item) {
        try? FileManager.default.removeItem(atPath: item.path)
        items.removeAll { $0.id == item.id }
        save()
    }

    private func finish(_ video: Video, at url: URL) {
        items.removeAll { $0.id == video.id }
        items.insert(Item(id: video.id, title: video.title, channelName: video.channelName, path: url.path, date: Date()), at: 0)
        clear(video.id)
        save()
    }

    private func clear(_ videoId: String) {
        states[videoId] = nil
        videos[videoId] = nil
        tasks[videoId] = nil
    }

    private func save() { try? store.save(Saved(items: items)) }

    // MARK: Fetching

    private nonisolated static func download(
        _ video: Video,
        progress: @escaping @Sendable (Double) -> Void,
        finishing: @escaping @Sendable () -> Void
    ) async throws -> URL {
        let info = try await SharedEngine.player(videoId: video.id)
        let setting = UserDefaults.standard.string(forKey: "preferredQuality") ?? "1080p"
        let maxHeight = Int(setting.dropLast()) ?? 1080

        let videos = info.adaptiveFormats.filter { $0.isVideo && $0.isAVFoundationCompatible }
        let audios = info.adaptiveFormats.filter { $0.isAudio && $0.isAVFoundationCompatible }
        let fitting = videos.filter { ($0.height ?? 0) <= maxHeight }
        let bestVideo = (fitting.isEmpty ? videos : fitting).max { ($0.height ?? 0, $0.bitrate) < ($1.height ?? 0, $1.bitrate) }
        let defaultAudios = audios.filter(\.isDefaultAudioTrack)
        let bestAudio = (defaultAudios.isEmpty ? audios : defaultAudios).max { $0.bitrate < $1.bitrate }

        let directory = try destinationDirectory()
        let target = directory.appendingPathComponent("\(safeName(info.video.title.isEmpty ? video.title : info.video.title)) [\(video.id)].mp4")
        try? FileManager.default.removeItem(at: target)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("flow-download-\(video.id)", isDirectory: true)
        try? FileManager.default.removeItem(at: scratch)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        if let bestVideo, let bestAudio {
            let videoFile = scratch.appendingPathComponent("video.mp4")
            let audioFile = scratch.appendingPathComponent("audio.m4a")
            // Video is most of the bytes, so it gets most of the progress bar.
            try await fetch(bestVideo, of: video.id, userAgent: info.userAgent, to: videoFile) { progress($0 * 0.9) }
            try await fetch(bestAudio, of: video.id, userAgent: info.userAgent, to: audioFile) { progress(0.9 + $0 * 0.1) }
            finishing()
            try await join(video: videoFile, audio: audioFile, into: target, length: info.video.duration)
        } else if let muxed = info.bestMuxed {
            try await fetch(muxed, of: video.id, userAgent: info.userAgent, to: target, progress: progress)
        } else {
            throw InnerTubeError.noPlayableStream
        }
        return target
    }

    private nonisolated static func destinationDirectory() throws -> URL {
        // With the Downloads-folder entitlement this is the real ~/Downloads.
        let downloads = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = downloads.appendingPathComponent("Flow", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private nonisolated static func safeName(_ title: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = title.components(separatedBy: bad).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String((cleaned.isEmpty ? "Video" : cleaned).prefix(120))
    }

    /// Downloads `format` to `file`, one 8 MB range at a time. YouTube sometimes refuses a
    /// URL partway through (403), so a failed range gets fresh URLs and carries on from there.
    private nonisolated static func fetch(
        _ format: StreamFormat, of videoId: String, userAgent: String, to file: URL, progress: @Sendable (Double) -> Void
    ) async throws {
        let chunk = 8 * 1024 * 1024
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }

        var url = format.url
        var agent = userAgent
        var offset = 0
        var total: Int?
        var failures = 0
        while total == nil || offset < total! {
            try Task.checkCancellation()
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            request.setValue("bytes=\(offset)-\(offset + chunk - 1)", forHTTPHeaderField: "Range")
            let data: Data
            let http: HTTPURLResponse
            do {
                let (body, response) = try await URLSession.shared.data(for: request)
                guard let answer = response as? HTTPURLResponse, answer.statusCode == 206 || answer.statusCode == 200 else {
                    throw InnerTubeError.http(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                }
                (data, http) = (body, answer)
            } catch {
                try Task.checkCancellation()
                failures += 1
                guard failures <= 4 else { throw error }
                try await Task.sleep(for: .seconds(failures))
                if failures > 1 { SharedEngine.resetVisitor() }
                // The same itag is the same file, so the bytes already saved still fit.
                if let info = try? await SharedEngine.player(videoId: videoId),
                   let fresh = (info.adaptiveFormats + [info.bestMuxed].compactMap { $0 })
                       .first(where: { $0.itag == format.itag && $0.isDefaultAudioTrack == format.isDefaultAudioTrack }) {
                    url = fresh.url
                    agent = info.userAgent
                }
                continue
            }
            failures = 0
            if total == nil {
                // "Content-Range: bytes 0-8388607/123456789"
                if let range = http.value(forHTTPHeaderField: "Content-Range"), let size = range.split(separator: "/").last.flatMap({ Int($0) }) {
                    total = size
                } else {
                    total = data.count   // the server ignored Range and sent everything
                }
            }
            try handle.write(contentsOf: data)
            offset += data.count
            if data.isEmpty { break }
            progress(min(1, Double(offset) / Double(max(total ?? offset, 1))))
        }
        if let total, offset < total { throw InnerTubeError.noPlayableStream }
    }

    /// Lays the picture and the sound on one timeline and saves them as one MP4, copying
    /// the streams as they are (no re-encoding, so it takes seconds).
    private nonisolated static func join(video videoFile: URL, audio audioFile: URL, into target: URL, length: TimeInterval?) async throws {
        let videoAsset = AVURLAsset(url: videoFile)
        let audioAsset = AVURLAsset(url: audioFile)
        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first else {
            throw InnerTubeError.noPlayableStream
        }
        // AVFoundation reads these fragmented files' picture length as double the real one, so
        // cap both tracks at the sound's length (accurate) and at the length YouTube gave.
        var duration = try await audioAsset.load(.duration)
        if let length, length > 0 { duration = min(duration, CMTime(seconds: length, preferredTimescale: 600)) }
        let range = CMTimeRange(start: .zero, duration: duration)
        let composition = AVMutableComposition()
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw InnerTubeError.noPlayableStream
        }
        try await session.export(to: target, as: .mp4)
    }
}
