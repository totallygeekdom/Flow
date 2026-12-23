import Foundation
import FlowCore

/// Android's search filters (`SearchFilter.kt`). The raw values are Android's enum names, which is
/// how they're sent to the shared core and kept in search history.
struct QueryFilter: Equatable, Sendable {
    var type = QueryType.all
    var duration = QueryDuration.any
    var date = QueryDate.any
    var sort = QuerySort.relevance
    var features: Set<QueryFeature> = []
    var watched = QueryWatched.any

    /// How many narrowing choices are on, for the badge on the filter button.
    var activeCount: Int {
        [type != .all, duration != .any, date != .any, sort != .relevance, watched != .any].filter { $0 }.count
            + features.count
    }

    /// One line naming the filters, for a history entry; channels and playlists ignore the video ones.
    var summary: String {
        var parts: [String] = []
        if type != .all { parts.append(type.label) }
        if type.hasVideoFilters {
            if duration != .any { parts.append(duration.label) }
            if date != .any { parts.append(date.label) }
            if watched != .any { parts.append(watched.label) }
        }
        if sort != .relevance { parts.append(sort.label) }
        parts += QueryFeature.allCases.filter(features.contains).map(\.label)
        return parts.joined(separator: " · ")
    }
}

/// In the order of Android's filter chips.
enum QueryType: String, CaseIterable {
    case all = "ALL", shorts = "SHORTS", videos = "VIDEOS", live = "LIVE"
    case channels = "CHANNELS", playlists = "PLAYLISTS", movies = "MOVIES"

    var label: String {
        switch self {
        case .all: "All"
        case .shorts: "Shorts"
        case .videos: "Videos"
        case .live: "Live"
        case .channels: "Channels"
        case .playlists: "Playlists"
        case .movies: "Movies"
        }
    }

    var hasVideoFilters: Bool { self != .channels && self != .playlists }
}

enum QueryDuration: String, CaseIterable {
    case any = "ANY", short = "UNDER_3_MINUTES", medium = "THREE_TO_20_MINUTES", long = "OVER_20_MINUTES"

    var label: String {
        switch self {
        case .any: "Any duration"
        case .short: "Under 3 minutes"
        case .medium: "3–20 minutes"
        case .long: "Over 20 minutes"
        }
    }
}

enum QueryDate: String, CaseIterable {
    case any = "ANY", hour = "LAST_HOUR", today = "TODAY", week = "THIS_WEEK", month = "THIS_MONTH", year = "THIS_YEAR"

    var label: String {
        switch self {
        case .any: "Any time"
        case .hour: "Last hour"
        case .today: "Today"
        case .week: "This week"
        case .month: "This month"
        case .year: "This year"
        }
    }
}

enum QuerySort: String, CaseIterable {
    case relevance = "RELEVANCE", views = "VIEW_COUNT"

    var label: String { self == .relevance ? "Relevance" : "View count" }
}

enum QueryWatched: String, CaseIterable {
    case any = "ANY", unwatched = "UNWATCHED", watched = "WATCHED"

    var label: String {
        switch self {
        case .any: "Watched or not"
        case .unwatched: "Unwatched"
        case .watched: "Watched"
        }
    }
}

enum QueryFeature: String, CaseIterable {
    case hd = "HD", fourK = "FOUR_K", hdr = "HDR", subtitles = "SUBTITLES", creativeCommons = "CREATIVE_COMMONS"
    case threeSixty = "THREE_SIXTY", vr180 = "VR180", threeD = "THREE_D", location = "LOCATION", purchased = "PURCHASED"

    var label: String {
        switch self {
        case .hd: "HD"
        case .fourK: "4K"
        case .hdr: "HDR"
        case .subtitles: "Subtitles/CC"
        case .creativeCommons: "Creative Commons"
        case .threeSixty: "360°"
        case .vr180: "VR180"
        case .threeD: "3D"
        case .location: "Location"
        case .purchased: "Purchased"
        }
    }
}

/// A channel card in the results, with the uploads YouTube shows under it.
struct SearchChannelResult {
    let channel: Channel
    let handle: String
    let videoCount: Int
    let isVerified: Bool
    let latestTitle: String?
    let latest: [Video]
}

/// A row of videos, Shorts or posts that YouTube puts between results.
struct SearchStrip {
    enum Kind: String { case shorts, videos, posts }
    let id: String
    let kind: Kind
    let title: String?
    let videos: [Video]
    let posts: [ChannelPost]
    /// How many videos show before "Show more"; nil shows all.
    let collapsedCount: Int?
}

enum SearchItem: Identifiable {
    case video(Video)
    case channel(SearchChannelResult)
    case playlist(Playlist)
    case strip(SearchStrip)

    var id: String {
        switch self {
        case .video(let video): "video:\(video.id)"
        case .channel(let result): "channel:\(result.channel.id)"
        case .playlist(let playlist): "playlist:\(playlist.id)"
        case .strip(let strip): "strip:\(strip.id)"
        }
    }

    /// Videos and playlists share a row of the grid; cards and strips take a whole one.
    var takesWholeRow: Bool {
        switch self {
        case .video, .playlist: false
        case .channel, .strip: true
        }
    }
}

/// YouTube changed or questioned the spelling of what you typed.
struct SearchSpelling {
    struct Run { let text: String; let changed: Bool }
    let showingResultsFor: Bool
    let correctedQuery: String
    let originalQuery: String?
    let runs: [Run]

    /// The corrected query, with the changed words in italics as YouTube marks them.
    var styled: AttributedString {
        runs.reduce(into: AttributedString()) { text, run in
            var part = AttributedString(run.text)
            if run.changed { part.inlinePresentationIntent = .emphasized }
            text += part
        }
    }
}

struct SearchPage {
    let items: [SearchItem]
    let continuation: String?
    let correction: SearchSpelling?
    let musicFallback: Bool
}

struct SearchSession {
    let page: (_ continuation: String?) async throws -> SearchPage
}

struct SearchSuggestionRow {
    let text: String
    let detail: String
    let imageURL: URL?
}

struct SearchHistoryEntry: Identifiable {
    let id: String
    let query: String
    /// Nil when the search ran unfiltered.
    let filter: QueryFilter?
}

enum SearchSubmission {
    case search(String)
    case video(String, isShort: Bool)
    case playlist(String)
    case channel(String)
    case unsupported
}
