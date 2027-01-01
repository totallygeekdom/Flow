import Foundation
import FlowCore
import FlowShared

/// What Home shows, as FlowHome last published it.
struct HomeSnapshot: Sendable {
    struct Card: Identifiable, Sendable {
        var video: CoreVideo
        /// Android says this under the title of a channel memory card.
        var fromChannelMemory: Bool
        /// Why the card is on Home.
        var why: String
        var id: String { video.id }
    }

    struct Chip: Identifiable, Equatable, Sendable {
        var key: String
        var label: String
        var id: String { key }
    }

    struct Mix: Identifiable, Sendable {
        var seed: CoreVideo
        var videos: [CoreVideo]
        var id: String { seed.id }
    }

    /// What the selected chip shows. All is the feed itself.
    enum ChipStatus: String, Sendable {
        case all, loading, videos, mixes, empty, failed
    }

    var chips: [Chip] = []
    var selectedChip = "all"
    var chipStatus = ChipStatus.all
    var chipVideos: [CoreVideo] = []
    var mixes: [Mix] = []
    var isRefreshingChip = false

    var version: Int64 = 0
    var cards: [Card] = []
    var shorts: [CoreVideo] = []
    var continueWatchingIds: [String] = []
    var isLoading = false
    var isLoadingMore = false
    var isRefreshing = false
    var hasMorePages = true
    var loadMoreFailed = false
    var error: String?
    var hasNewVideos = false
    /// Counts refreshes that failed while the old feed stayed up.
    var refreshFailures = 0
}

/// Home's settings, with Android's starting values.
struct HomePreferences: Equatable, Sendable {
    var subscriptionsOnHome = true
    var shortsShelf = true
    var hideWatched = false
    /// Android's enum name.
    var watchedThreshold = "ALMOST_FINISHED"
    var continueWatching = true
    var hideWatchedShorts = true
    var chipsEnabled = true
    var region = "US"

    static var current: HomePreferences {
        let defaults = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        return HomePreferences(
            subscriptionsOnHome: flag("homeSubscriptionsEnabled", true),
            shortsShelf: flag("homeShortsShelfEnabled", true),
            hideWatched: flag("hideWatchedVideosFromHome", false),
            watchedThreshold: defaults.string(forKey: "watchedThreshold") ?? "ALMOST_FINISHED",
            continueWatching: flag("continueWatchingEnabled", true),
            hideWatchedShorts: flag("hideWatchedShorts", true),
            chipsEnabled: flag("homeChipsEnabled", true),
            region: defaults.string(forKey: "trendingRegion") ?? "US"
        )
    }
}

/// Android's Home (mac/SharedCore's FlowHome, which runs Android's own loader).
enum SharedHome {
    private static var shared: FlowHome { FlowHome.shared }

    /// The same folder SharedRecommendations keeps the Kotlin brain in.
    static func start() async throws {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/SharedNeuro", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await shared.start(directory: directory.path)
    }

    /// What the Kotlin feeds read from the Mac's library.
    static func sharedLibrary(_ data: LibraryData, feed: [CoreVideo]) -> SharedHomeLibrary {
        SharedHomeLibrary(
            subscriptions: data.subscriptions.map {
                SharedChannel(id: $0.id, name: $0.name, thumbnailUrl: $0.thumbnailURL?.absoluteString ?? "", subscriberCount: 0)
            },
            feed: feed.map {
                SharedDatedVideo(video: SharedRecommendations.sharedVideo($0), timestampMillis: millis($0.publishedAt))
            },
            history: data.history.map { entry in
                let duration = entry.video.duration ?? 0
                let finished = entry.progress >= 0.999
                let length = duration > 0 ? duration : (finished ? 1 : 0)
                let position = finished ? length : (entry.position ?? entry.progress * length)
                return SharedHistoryEntry(
                    video: SharedRecommendations.sharedVideo(entry.video),
                    positionMillis: Int64(position * 1000),
                    durationMillis: Int64(length * 1000),
                    watchedAtMillis: millis(entry.watchedAt)
                )
            },
            liked: data.liked.map(SharedRecommendations.sharedVideo),
            dislikedIds: data.dislikedVideoIds,
            playlistVideos: (data.watchLater + data.userPlaylists.flatMap(\.videos)).map(SharedRecommendations.sharedVideo),
            blockedChannelIds: data.blockedChannels.map(\.id)
        )
    }

    static func update(_ data: LibraryData, feed: [CoreVideo], preferences: HomePreferences) async throws {
        let library = sharedLibrary(data, feed: feed)
        let settings = SharedHomeSettings(
            region: preferences.region,
            subscriptionsOnHome: preferences.subscriptionsOnHome,
            shortsShelf: preferences.shortsShelf,
            hideWatched: preferences.hideWatched,
            watchedThreshold: preferences.watchedThreshold,
            continueWatching: preferences.continueWatching,
            hideWatchedShorts: preferences.hideWatchedShorts,
            chipsEnabled: preferences.chipsEnabled
        )
        try await shared.update(library: library, settings: settings)
    }

    static func nextState(after version: Int64) async throws -> HomeSnapshot {
        let state = try await shared.nextState(after: version)
        return HomeSnapshot(
            chips: state.chips.chips.map { HomeSnapshot.Chip(key: $0.key, label: $0.label) },
            selectedChip: state.chips.selected,
            chipStatus: HomeSnapshot.ChipStatus(rawValue: state.chips.status) ?? .all,
            chipVideos: state.chips.videos.map { SharedEngine.video(from: $0) },
            mixes: state.chips.mixes.map { mix in
                HomeSnapshot.Mix(seed: SharedEngine.video(from: mix.seed), videos: mix.videos.map { SharedEngine.video(from: $0) })
            },
            isRefreshingChip: state.chips.isRefreshing,
            version: state.version,
            cards: state.cards.map {
                HomeSnapshot.Card(video: SharedEngine.video(from: $0.video), fromChannelMemory: $0.fromChannelMemory, why: $0.why)
            },
            shorts: state.shorts.map { SharedEngine.video(from: $0) },
            continueWatchingIds: state.continueWatchingIds,
            isLoading: state.isLoading,
            isLoadingMore: state.isLoadingMore,
            isRefreshing: state.isRefreshing,
            hasMorePages: state.hasMorePages,
            loadMoreFailed: state.loadMoreFailed,
            error: state.error,
            hasNewVideos: state.hasNewVideos,
            refreshFailures: Int(state.refreshFailures)
        )
    }

    static func show() async throws { try await shared.show() }
    static func hide() async throws { try await shared.hide() }
    static func refresh() async throws { try await shared.refresh() }
    static func showNewVideos() async throws { try await shared.showNewVideos() }
    static func retryLoadMore() async throws { try await shared.retryLoadMore() }
    static func viewportChanged(_ index: Int) async throws { try await shared.viewportChanged(lastVisibleIndex: Int32(index)) }
    static func cardsSeen(_ ids: [String]) async throws { try await shared.cardsSeen(ids: ids) }
    static func shortsSeen(_ ids: [String]) async throws { try await shared.shortsSeen(ids: ids) }
    static var regionCodes: [String] { shared.regionCodes() }
    static func selectChip(_ key: String) async throws { try await shared.selectChip(key: key) }
    static func refreshChip() async throws { try await shared.refreshChip() }
    static func chipCardShown(_ id: String) async throws { try await shared.chipCardShown(videoId: id) }
    static func opened(_ id: String) async throws { try await shared.opened(videoId: id) }
    static func notInterested(_ id: String, channelId: String) async throws {
        try await shared.notInterested(videoId: id, channelId: channelId)
    }
    static func markedWatched(_ id: String) async throws { try await shared.markedWatched(videoId: id) }
    static func restored(_ id: String) async throws { try await shared.restored(videoId: id) }
    static func dropChannel(_ id: String) async throws { try await shared.dropChannel(channelId: id) }

    private static func millis(_ date: Foundation.Date?) -> Int64 {
        guard let date else { return 0 }
        return Int64(date.timeIntervalSince1970 * 1000)
    }
}
