import Foundation
import AppKit
import FlowCore
import WidgetKit

/// Keeps the widgets' snapshot current while Flow is open, and reloads them when it changes.
/// Android's widget sources (`widget/`), without the music.
@MainActor
enum WidgetFeed {
    private static var last: WidgetSnapshot?

    static func keepCurrent(library: LibraryModel, downloads: DownloadManager) async {
        while !Task.isCancelled {
            await update(library: library, downloads: downloads)
            try? await Task.sleep(for: .seconds(30))
        }
    }

    static func update(library: LibraryModel, downloads: DownloadManager) async {
        var snapshot = WidgetSnapshot()
        snapshot.continueWatching = Array(library.data.history
            .filter { !$0.video.isShort && $0.progress >= 0.03 && $0.progress <= 0.90 }
            .prefix(8)
            .map { entry in
                var item = row(entry.video)
                item.progress = entry.progress
                item.minutesLeft = entry.video.duration.map { max(1, Int(($0 * (1 - entry.progress) / 60).rounded(.up))) }
                return item
            })
        snapshot.downloads = Array(downloads.items.sorted { $0.date > $1.date }.prefix(8).map { row($0.video) })
        snapshot.downloading = downloads.jobs.filter { $0.status != "FAILED" && $0.status != "CANCELLED" }.count
        let watchLater = [(WidgetSnapshot.watchLaterID, "Watch Later", library.data.watchLater)]
        let own = library.data.userPlaylists.map { ($0.id, $0.name, $0.videos) }
        snapshot.playlists = (watchLater + own).map { id, name, videos in
            WidgetSnapshot.Playlist(id: id, name: name, count: videos.count, items: videos.prefix(8).map { row($0) })
        }
        snapshot.week = await week()
        guard snapshot != last else { return }
        do {
            try snapshot.write()
            last = snapshot
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            print("Widgets: couldn't write their snapshot: \(error)")
        }
    }

    private static func row(_ video: Video) -> WidgetSnapshot.Item {
        WidgetSnapshot.Item(id: video.id, title: video.title, channel: video.channelName, thumbnail: video.thumbnailURL)
    }

    /// The last seven days from the Recap ledgers, which keep them by month.
    private static func week() async -> [WidgetSnapshot.Day] {
        let calendar = Calendar.current
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: .now) }
        func key(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        var watched: [String: Int64] = [:]
        for month in Set(days.map { String(key($0).prefix(7)) }) {
            for day in await Recap.summary(month)?.days ?? [] {
                watched[day.date] = day.watchedMs
            }
        }
        return days.map { WidgetSnapshot.Day(date: key($0), watchedMs: watched[key($0)] ?? 0) }
    }
}
