import Foundation
import FlowCore
import FlowShared

/// Search through Android's own paging source and history rules (see FlowSearch.kt).
extension SharedEngine {
    /// One search; ask it for pages. Make a new one when the query or a filter changes.
    static func searchSession(_ query: String, filter: QueryFilter, exactQuery: Bool,
                              blockedChannelIds: [String], watchedIds: [String]) -> SearchSession {
        let defaults = UserDefaults.standard
        let session = SharedSearchSession(
            query: query,
            filter: shared(filter),
            exactQuery: exactQuery,
            shortsContentEnabled: defaults.object(forKey: "shortsContentEnabled") as? Bool ?? true,
            shortsInSearchWhenHidden: defaults.bool(forKey: "searchShortsWhenHidden"),
            blockedChannelIds: blockedChannelIds,
            watchedIds: watchedIds
        )
        return SearchSession { continuation in
            let page = try await session.page(continuation: continuation)
            return SearchPage(
                items: page.items.compactMap(searchItem(from:)),
                continuation: page.continuation,
                correction: page.correction.map { correction in
                    SearchSpelling(
                        showingResultsFor: correction.showingResultsFor,
                        correctedQuery: correction.correctedQuery,
                        originalQuery: correction.originalQuery,
                        runs: correction.runs.map { SearchSpelling.Run(text: $0.text, changed: $0.changed) }
                    )
                },
                musicFallback: page.musicFallback
            )
        }
    }

    /// Nil when the request failed, so the rows on screen should stay.
    static func searchSuggestions(for query: String) async -> [SearchSuggestionRow]? {
        guard let found = try? await FlowSearch.shared.suggestions(query: query) else { return nil }
        return found.map { SearchSuggestionRow(text: $0.text, detail: $0.detail, imageURL: URL(string: $0.imageUrl)) }
    }

    /// Typed text as a search, or the thing to open when it is a YouTube link.
    static func submission(_ text: String) async -> SearchSubmission {
        guard let result = try? await FlowSearch.shared.submission(text: text) else { return .search(text) }
        guard let link = result.link else { return .search(result.query ?? text) }
        switch link.kind {
        case "video", "short": return .video(link.id, isShort: link.kind == "short")
        case "playlist": return .playlist(link.id)
        case "channel": return .channel(link.id)
        default: return .unsupported
        }
    }

    static func searchHistory(_ stored: String, typed: String, autoDelete: Bool, retentionDays: Int) -> [SearchHistoryEntry] {
        FlowSearch.shared.history(
            stored: stored, typed: typed, autoDelete: autoDelete, retentionDays: Int32(retentionDays), nowMillis: now
        ).map { item in
            SearchHistoryEntry(id: item.id, query: item.query, filter: item.filter.map(filterState(from:)))
        }
    }

    static func rememberingSearch(_ stored: String, query: String, filter: QueryFilter, maxSize: Int) -> String {
        FlowSearch.shared.rememberSearch(
            stored: stored, query: query, filter: shared(filter), maxSize: Int32(maxSize), nowMillis: now
        )
    }

    static func removingSearch(_ stored: String, id: String) -> String {
        FlowSearch.shared.removeSearch(stored: stored, id: id)
    }

    private static var now: Int64 { Int64(Foundation.Date().timeIntervalSince1970 * 1000) }

    private static func shared(_ filter: QueryFilter) -> SharedSearchFilter {
        SharedSearchFilter(
            contentType: filter.type.rawValue,
            duration: filter.duration.rawValue,
            uploadDate: filter.date.rawValue,
            sortType: filter.sort.rawValue,
            features: filter.features.map(\.rawValue),
            watchState: filter.watched.rawValue
        )
    }

    private static func filterState(from shared: SharedSearchFilter) -> QueryFilter {
        QueryFilter(
            type: QueryType(rawValue: shared.contentType) ?? .all,
            duration: QueryDuration(rawValue: shared.duration) ?? .any,
            date: QueryDate(rawValue: shared.uploadDate) ?? .any,
            sort: QuerySort(rawValue: shared.sortType) ?? .relevance,
            features: Set(shared.features.compactMap(QueryFeature.init(rawValue:))),
            watched: QueryWatched(rawValue: shared.watchState) ?? .any
        )
    }

    private static func searchItem(from item: SharedSearchItem) -> SearchItem? {
        switch item.kind {
        case "video":
            return item.video.map { .video(video(from: $0)) }
        case "channel":
            guard let channel = item.channel else { return nil }
            return .channel(SearchChannelResult(
                channel: CoreChannel(
                    id: channel.id,
                    name: channel.name,
                    thumbnailURL: URL(string: channel.thumbnailUrl),
                    subscriberText: channel.subscriberCount > 0
                        ? "\(Int(channel.subscriberCount).formatted(.number.notation(.compactName))) subscribers" : nil
                ),
                handle: channel.handle,
                videoCount: Int(channel.videoCount),
                isVerified: channel.isVerified,
                latestTitle: item.title,
                latest: item.videos.map(video(from:))
            ))
        case "playlist":
            guard let playlist = item.playlist else { return nil }
            return .playlist(CorePlaylist(
                id: playlist.id,
                title: playlist.title,
                channelName: "",
                videoCount: playlist.videoCount > 0 ? Int(playlist.videoCount) : nil,
                thumbnailURL: URL(string: playlist.thumbnailUrl)
            ))
        default:
            guard let kind = SearchStrip.Kind(rawValue: item.kind) else { return nil }
            return .strip(SearchStrip(
                id: item.id,
                kind: kind,
                title: item.title,
                videos: item.videos.map(video(from:)),
                posts: item.posts.map(post(from:)),
                collapsedCount: item.collapsedCount >= 0 ? Int(item.collapsedCount) : nil
            ))
        }
    }
}
