import Foundation
import FlowCore
import SharedCore

/// Android's recap ledger (mac/SharedCore's FlowRecap): what you watch and do, kept by month.
@MainActor
enum Recap {
    private static var shared: FlowRecap { FlowRecap.shared }

    static func start(_ data: LibraryData) {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/SharedNeuro", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let watched = Dictionary(data.history.compactMap { entry in
            entry.video.channelId.map { (entry.video.id, $0) }
        }, uniquingKeysWith: { first, _ in first })
        shared.start(directory: directory.path, watched: watched)
    }

    static func progress(_ video: FlowCore.Video, isLive: Bool, position: Double, duration: Double) {
        shared.progress(
            videoId: video.id, title: video.title, channelName: video.channelName,
            channelId: video.channelId ?? "", channelAvatarUrl: video.channelThumbnailURL?.absoluteString ?? "",
            isShort: video.isShort, isLive: isLive,
            positionMs: milliseconds(position), durationMs: milliseconds(duration))
    }

    static func checkpoint() { shared.checkpoint() }

    static func finish() { shared.finish() }

    /// Saves before the app quits.
    static func flush() { shared.flush() }

    static func action(_ name: String) { shared.action(action: name) }

    static func disliked(_ video: FlowCore.Video) {
        shared.disliked(videoId: video.id, title: video.title, channelName: video.channelName,
                        atMillis: Int64(Date.now.timeIntervalSince1970 * 1000))
    }

    static func searched(_ query: String?) { shared.searched(query: query) }

    /// The recap forgets the words you searched for, keeping only how many searches.
    static func searchHistoryCleared() { shared.searchHistoryCleared() }

    static func months() async -> [String] { (try? await shared.months()) ?? [] }

    static func summary(_ period: String) async -> SharedRecap? { try? await shared.summary(period: period) }

    private static func milliseconds(_ seconds: Double) -> Int64 {
        seconds.isFinite ? Int64(seconds * 1000) : 0
    }
}
