import Foundation
import FlowCore
import FlowShared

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

    /// A master backup's recap file, or nil while there is nothing to save.
    static func backupJSON() async throws -> String? { try await shared.backupJson() }

    /// Replaces the recap's numbers with a backup's. False if they couldn't be read.
    static func restoreBackup(_ json: String) async throws -> Bool { try await shared.restoreBackup(json: json).boolValue }

    static func clearBackup() async throws { try await shared.clearBackup() }

    static func action(_ name: String) { shared.action(action: name) }
    static func actionUndone(_ name: String) { shared.actionUndone(action: name) }

    static func disliked(_ video: FlowCore.Video) {
        shared.disliked(videoId: video.id, title: video.title, channelName: video.channelName,
                        atMillis: Int64(Foundation.Date().timeIntervalSince1970 * 1000))
    }

    static func searched(_ query: String?) { shared.searched(query: query) }

    /// The recap forgets the words you searched for, keeping only how many searches.
    static func searchHistoryCleared() { shared.searchHistoryCleared() }

    /// The month or year that just closed with a recap waiting, "2026-11" or "2026".
    static func ready() async -> String? { (try? await shared.readyPeriod(today: nil)) ?? nil }

    static func markShown(_ period: String) { shared.markShown(period: period) }

    static func months() async -> [String] { (try? await shared.months()) ?? [] }

    static func summary(_ period: String) async -> RecapData? {
        guard let recap = try? await shared.summary(period: period) else { return nil }
        return RecapData(
            isEmpty: recap.isEmpty, totalMs: recap.totalMs, previousTotalMs: recap.previousTotalMs,
            views: Int(recap.views), activeDays: Int(recap.activeDays), longestStreak: Int(recap.longestStreak),
            days: recap.days.map { RecapData.Day(date: $0.date, watchedMs: $0.watchedMs) },
            hourCounts: recap.hourCounts.map(\.intValue), weekdayCounts: recap.weekdayCounts.map(\.intValue),
            longMs: recap.longMs, shortMs: recap.shortMs, liveMs: recap.liveMs, dislikes: Int(recap.dislikes),
            sponsorByCategory: recap.sponsorByCategory.map(row), topChannels: recap.topChannels.map(row),
            topVideos: recap.topVideos.map(row), topTopics: recap.topTopics.map(row), newTopics: recap.newTopics,
            discoveredChannels: recap.discoveredChannels.map(row), skippedVideos: recap.skippedVideos.map(row),
            likes: Int(recap.likes), saves: Int(recap.saves), downloads: Int(recap.downloads),
            notInterested: Int(recap.notInterested), blocked: Int(recap.blocked), searches: Int(recap.searches),
            topQueries: recap.topQueries.map(row), sponsorSavedMs: recap.sponsorSavedMs,
            otherDevicesMs: recap.otherDevicesMs, insights: recap.insights, story: recap.story
        )
    }

    private static func row(_ row: SharedRecapRow) -> RecapData.Row {
        RecapData.Row(id: row.id, name: row.name, count: Int(row.count), durationMs: row.durationMs,
                      detail: row.detail, imageUrl: row.imageUrl, kind: row.kind)
    }

    private static func milliseconds(_ seconds: Double) -> Int64 {
        seconds.isFinite ? Int64(seconds * 1000) : 0
    }
}
