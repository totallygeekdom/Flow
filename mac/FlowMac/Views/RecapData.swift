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
    /// Android's RecapInsight names.
    let insights: [String]
}
