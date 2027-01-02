import Foundation

/// One period's recap as the page shows it; `SharedRecapBridge` fills it from the shared core.
struct RecapData {
    struct Row: Identifiable {
        let id: String
        let name: String
        let count: Int
        let durationMs: Int64
        let detail: String
        let imageUrl: String
        /// Android's RankedKind: CHANNEL, VIDEO or OTHER.
        let kind: String
    }

    /// A day, "2026-12-23", and the time watched on it.
    struct Day {
        let date: String
        let watchedMs: Int64
    }

    let isEmpty: Bool
    let totalMs: Int64
    /// The period before this one, or -1 when there's nothing to compare with.
    let previousTotalMs: Int64
    let views: Int
    let activeDays: Int
    let longestStreak: Int
    let days: [Day]
    /// Counted views per hour, 0 to 23, and per weekday, Monday first.
    let hourCounts: [Int]
    let weekdayCounts: [Int]
    let longMs: Int64
    let shortMs: Int64
    let liveMs: Int64
    let dislikes: Int
    let sponsorByCategory: [Row]
    let topChannels: [Row]
    let topVideos: [Row]
    let topTopics: [Row]
    let newTopics: [String]
    let discoveredChannels: [Row]
    let skippedVideos: [Row]
    let likes: Int
    let saves: Int
    let downloads: Int
    let notInterested: Int
    let blocked: Int
    let searches: Int
    let topQueries: [Row]
    let sponsorSavedMs: Int64
    /// Time from your other linked devices, which `totalMs` includes.
    let otherDevicesMs: Int64
    /// Android's RecapInsight names.
    let insights: [String]
    /// The story's pages in order, by Android's StoryPage names.
    let story: [String]
}

/// The recap's words, shared by its cards and its story.
enum RecapText {
    static let insights: [String: (String, String)] = [
        "NIGHT_OWL": ("Night owl", "A big share of your time was late at night"),
        "EARLY_BIRD": ("Early bird", "You like to start early in the day"),
        "WEEKEND_WATCHER": ("Weekend regular", "Weekends are when you settle in"),
        "LOYAL": ("Loyal viewer", "One channel got a big part of your time"),
        "EXPLORER": ("Explorer", "You found lots of new channels and artists"),
        "MARATHON": ("Marathoner", "At least one day went past three hours"),
        "TIME_SAVER": ("Time saver", "SponsorBlock gave you real time back"),
    ]

    static func counted(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    static func spent(_ milliseconds: Int64) -> String {
        let minutes = Int(milliseconds / 60_000)
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    static func topic(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// The day "2026-12-23" names.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func daysInMonth(_ key: String) -> Int {
        day(key + "-01").flatMap { Calendar.current.range(of: .day, in: .month, for: $0)?.count } ?? 31
    }

    /// "December 2026" for "2026-12"; a year stays as it is.
    static func period(_ key: String) -> String {
        guard let date = day(key + "-01") else { return key }
        return date.formatted(.dateTime.month(.wide).year())
    }
}
