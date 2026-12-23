import Foundation
import FlowCore

/// Your subscriptions, watch history and FlowNeuro brain, plus the feeds
/// built from them. Everything is saved to disk after each change.
/// A request to name a playlist: a new one (optionally starting with `adding`), or `renaming` an existing one.
struct PlaylistNameRequest: Identifiable {
    let id = UUID()
    var renaming: UserPlaylist?
    var adding: Video?
}

@MainActor
@Observable
final class LibraryModel {
    private(set) var data: LibraryData
    private(set) var neuro: FlowNeuro
    /// Set to ask for a playlist name (new, or renaming); ContentView shows the alert.
    var nameRequest: PlaylistNameRequest?

    private(set) var subscriptionFeed: [Video] = []
    private(set) var homeFeed: [Video] = []
    private(set) var isLoadingSubscriptions = false
    private(set) var isLoadingHome = false
    private(set) var lastError: String?
    /// Set after you watch something, so Home refreshes itself next time it appears.
    private(set) var homeIsStale = false
    /// What Android's FlowNeuro has learned, read after each change while the shared engine is on.
    private var sharedInterests: [String]?
    private var sharedTotalInteractions: Int?

    private let dataStore = JSONFileStore<LibraryData>(filename: "library.json")
    private let brainStore = JSONFileStore<UserBrain>(filename: "brain.json")

    init() {
        data = dataStore.load() ?? LibraryData()
        neuro = FlowNeuro(brain: brainStore.load() ?? UserBrain())
        // Settings > Feeds & content > Refresh on launch (Android's default: off).
        if UserDefaults.standard.bool(forKey: "refreshSubscriptionsOnLaunch") {
            Task { await refreshSubscriptions() }
        }
    }

    // MARK: Subscriptions

    func isSubscribed(_ channelId: String?) -> Bool {
        guard let channelId else { return false }
        return data.isSubscribed(channelId)
    }

    func toggleSubscription(_ channel: Channel) {
        let probe = Video(id: "", title: "", channelName: channel.name, channelId: channel.id)
        if data.isSubscribed(channel.id) {
            data.subscriptions.removeAll { $0.id == channel.id }
            subscriptionFeed.removeAll { $0.channelId == channel.id }
            learn(.unsubscribed, video: probe)
        } else {
            data.subscriptions.append(channel)
            data.subscriptions.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            learn(.subscribed, video: probe)
            Task { await refreshSubscriptions() }
        }
        save()
    }

    /// Fetches every subscribed channel's RSS feed, eight at a time, and
    /// merges them newest first.
    func refreshSubscriptions() async {
        guard !isLoadingSubscriptions else { return }
        isLoadingSubscriptions = true
        defer { isLoadingSubscriptions = false }
        subscriptionFeed = await Self.fetchFeeds(for: data.subscriptions.map(\.id))
            .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
    }

    private nonisolated static func fetchFeeds(for channelIds: [String]) async -> [Video] {
        var videos: [Video] = []
        for batch in stride(from: 0, to: channelIds.count, by: 8).map({ Array(channelIds[$0..<min($0 + 8, channelIds.count)]) }) {
            await withTaskGroup(of: [Video].self) { group in
                for id in batch {
                    group.addTask { (try? await InnerTube.shared.channelFeed(channelId: id).videos) ?? [] }
                }
                for await feed in group { videos += feed }
            }
        }
        return videos
    }

    // MARK: Home

    /// Builds the Home feed: candidates from your subscriptions, videos
    /// related to what you watched last, and searches for your top interests,
    /// all ranked by FlowNeuro.
    func refreshHome() async {
        guard !isLoadingHome else { return }
        isLoadingHome = true
        homeIsStale = false
        lastError = nil
        defer { isLoadingHome = false }

        if subscriptionFeed.isEmpty, !data.subscriptions.isEmpty { await refreshSubscriptions() }
        let seeds = data.history.prefix(3).map(\.video.id)
        let queries = await discoveryQueries(limit: 3)

        let (found, firstError) = await withTaskGroup(of: Result<[Video], Error>.self) { group in
            for id in seeds {
                group.addTask {
                    do { return .success(try await InnerTube.shared.related(videoId: id)) } catch { return .failure(error) }
                }
            }
            for query in queries {
                group.addTask {
                    do { return .success(try await InnerTube.shared.search(query)) } catch { return .failure(error) }
                }
            }
            var all: [Video] = []
            var firstError: Error?
            for await result in group {
                switch result {
                case .success(let videos): all += videos
                case .failure(let error): firstError = firstError ?? error
                }
            }
            return (all, firstError)
        }

        // Videos you've already started are in Library; Home is for new ones.
        let watched = Set(data.history.map(\.video.id))
        let candidates = visible(subscriptionFeed + found).filter { !watched.contains($0.id) }
        if candidates.isEmpty, !(seeds.isEmpty && queries.isEmpty) {
            lastError = firstError.map { "Couldn't reach YouTube: \($0.localizedDescription)" } ?? "Couldn't reach YouTube."
        }
        homeFeed = Array(await rank(candidates).prefix(60))
        refreshSharedStats()
    }

    private func discoveryQueries(limit: Int) async -> [String] {
        if SharedRecommendations.isEnabled {
            do { return try await SharedRecommendations.discoveryQueries(limit: limit) } catch {
                print("Shared FlowNeuro: discovery queries failed, using the Swift engine: \(error)")
            }
        }
        return neuro.discoveryQueries(limit: limit)
    }

    private func rank(_ candidates: [Video]) async -> [Video] {
        let subscribed = Set(data.subscriptions.map(\.id))
        if SharedRecommendations.isEnabled {
            do { return try await SharedRecommendations.rank(candidates, subscribedChannels: subscribed) } catch {
                print("Shared FlowNeuro: ranking failed, using the Swift engine: \(error)")
            }
        }
        return neuro.rank(candidates, subscribedChannels: subscribed)
    }

    // MARK: Recommendations

    /// Your top interests, from whichever FlowNeuro is building Home.
    func topInterests(limit: Int = 8) -> [String] {
        if SharedRecommendations.isEnabled, let sharedInterests { return Array(sharedInterests.prefix(limit)) }
        return neuro.topInterests(limit: limit)
    }

    /// How many videos FlowNeuro has learned from.
    var totalInteractions: Int {
        if SharedRecommendations.isEnabled, let sharedTotalInteractions { return sharedTotalInteractions }
        return neuro.brain.totalInteractions
    }

    /// Teaches both engines. The Swift one always learns, so turning the shared engine
    /// off later still leaves a trained Home.
    private func learn(_ interaction: Interaction, video: Video, description: String? = nil) {
        neuro.record(interaction, video: video, description: description)
        sharedNeuro("record") { try await SharedRecommendations.record(interaction, video: video, description: description) }
    }

    /// Runs `work` on Android's FlowNeuro when the shared engine is on, then rereads what it shows.
    private func sharedNeuro(_ what: String, _ work: @escaping @Sendable () async throws -> Void) {
        guard SharedRecommendations.isEnabled else { return }
        Task {
            do {
                try await work()
                sharedInterests = try await SharedRecommendations.interests(limit: 8)
                sharedTotalInteractions = try await SharedRecommendations.totalInteractions()
            } catch {
                print("Shared FlowNeuro: \(what) failed: \(error)")
            }
        }
    }

    /// Reads the shared engine's interests, for Settings and Home's chips.
    func refreshSharedStats() {
        sharedNeuro("load") {}
    }

    func didSearch(_ query: String) {
        sharedNeuro("search") { try await SharedRecommendations.searched(query) }
    }

    // MARK: Watching

    func didStartWatching(_ video: Video) {
        data.recordWatch(video)
        sharedNeuro("open") { try await SharedRecommendations.opened(video) }
        save()
    }

    /// Called when you leave a video: saves how far you got and teaches FlowNeuro, by Android's
    /// rules (see `WatchRules`). `furthest` is the furthest point reached, `position` where you were.
    func didFinishWatching(_ video: Video, furthest: Double, duration: Double, position: Double, description: String?) {
        var progress = duration > 0 ? min(furthest / duration, 1) : 0
        // A finished Short is stored as fully watched.
        if video.isShort, progress >= WatchRules.shortCompleteFraction { progress = 1 }
        data.updateProgress(videoId: video.id, progress: progress, position: position)

        let signal = video.isShort
            ? WatchRules.shortSignal(furthest: furthest, duration: duration)
            : WatchRules.videoSignal(furthest: furthest, duration: duration)
        switch signal {
        case .watched(let fraction): learn(.watched(progress: fraction), video: video, description: description)
        case .skipped: learn(.skipped, video: video)
        case nil: break
        }
        // What you just watched changes your recommendations; Home rebuilds when next shown.
        if signal != nil { homeIsStale = true }
        save()
    }

    func resumePosition(for video: Video) -> Double? {
        data.resumePosition(videoId: video.id, duration: video.duration ?? 0)
    }

    /// How much of `videoId` you've watched (0...1), for the red bar on thumbnails.
    func watchedFraction(_ videoId: String) -> Double {
        data.history.first { $0.id == videoId }?.progress ?? 0
    }

    // MARK: Liked, Watch Later, saved playlists

    func isLiked(_ video: Video) -> Bool { data.isLiked(video.id) }
    func isInWatchLater(_ video: Video) -> Bool { data.isInWatchLater(video.id) }
    func isSaved(_ playlist: Playlist) -> Bool { data.isSaved(playlist.id) }

    /// `learns` is false for Shorts: Android records no recommendation signal for a Short's like.
    func toggleLike(_ video: Video, description: String? = nil, learns: Bool = true) {
        if data.toggleLike(video), learns {
            learn(.liked, video: video, description: description)
            homeIsStale = true
        }
        save()
    }

    func isDisliked(_ video: Video) -> Bool { data.isDisliked(video.id) }

    func toggleDislike(_ video: Video, description: String? = nil) {
        if data.toggleDislike(video.id) {
            learn(.disliked, video: video, description: description)
            homeIsStale = true
        }
        save()
    }

    /// Android's Mark watched: the whole video counts as watched, and FlowNeuro learns only
    /// the part you actually played (from 20%).
    func setWatched(_ watched: Bool, video: Video) {
        let played = watchedFraction(video.id)
        if watched, played >= 0.2 { learn(.watched(progress: played), video: video) }
        data.setWatched(watched, video: video)
        save()
    }

    /// "I want more like this" on a video card: a like for FlowNeuro, not added to Liked.
    func markInterested(_ video: Video) {
        learn(.liked, video: video)
        save()
    }

    func setNote(_ text: String, videoId: String) {
        data.setNote(text, videoId: videoId)
        save()
    }

    func toggleWatchLater(_ video: Video) {
        data.toggleWatchLater(video)
        save()
    }

    // MARK: Your own playlists

    @discardableResult
    func createPlaylist(named name: String, adding video: Video? = nil) -> String {
        let id = data.createPlaylist(named: name)
        if let video { data.togglePlaylistMembership(video, in: id) }
        save()
        return id
    }

    func renamePlaylist(_ id: String, to name: String) {
        data.renamePlaylist(id, to: name)
        save()
    }

    func deletePlaylist(_ id: String) {
        data.deletePlaylist(id)
        save()
    }

    func toggleSavedShort(_ video: Video) {
        data.toggleSavedShort(video)
        save()
    }

    func togglePlaylistMembership(_ video: Video, in id: String) {
        data.togglePlaylistMembership(video, in: id)
        save()
    }

    func toggleSaved(_ playlist: Playlist) {
        data.toggleSaved(playlist)
        save()
    }

    func notInterested(_ video: Video) {
        learn(.notInterested, video: video)
        homeFeed.removeAll { $0.id == video.id }
        save()
    }

    /// Hides a channel everywhere: Home, Subscriptions and related lists.
    func blockChannel(_ channel: Channel) {
        data.blockChannel(channel)
        homeFeed.removeAll { $0.channelId == channel.id }
        subscriptionFeed.removeAll { $0.channelId == channel.id }
        save()
    }

    /// The Shorts feed without blocked channels and, unless you turn it off, Shorts you finished.
    func shortsForFeed(_ shorts: [Video]) -> [Video] {
        let hidesWatched = UserDefaults.standard.object(forKey: "hideWatchedShorts") as? Bool ?? true
        let finished = hidesWatched
            ? Set(data.history.filter { $0.progress >= WatchRules.shortCompleteFraction }.map(\.id))
            : []
        return visible(shorts).filter { !finished.contains($0.id) }
    }

    func markPlayable(_ videoId: String) {
        guard data.unplayableVideoIds.contains(videoId) else { return }
        data.markPlayable(videoId)
        save()
    }

    func markUnplayable(_ videoId: String) {
        data.markUnplayable(videoId)
        save()
    }

    func setShortsHidden(_ hidden: Bool, for channel: Channel) {
        data.setShortsHidden(hidden, for: channel)
        save()
    }

    /// The Subscriptions feed with your settings applied (Settings > Feeds & content).
    var filteredSubscriptionFeed: [Video] {
        let defaults = UserDefaults.standard
        let unplayable = defaults.bool(forKey: "hideUnplayableSubscriptions") ? Set(data.unplayableVideoIds) : []
        return visible(subscriptionFeed, hideWatched: defaults.bool(forKey: "hideWatchedSubscriptions")).filter {
            !unplayable.contains($0.id) && !($0.isShort && data.hidesShorts(from: $0.channelId))
        }
    }

    func unblockChannel(_ id: String) {
        data.unblockChannel(id)
        save()
    }

    /// Keeps the videos you want to see: not from blocked channels, and with `hideWatched`
    /// not ones you've finished.
    func visible(_ videos: [Video], hideWatched: Bool = false) -> [Video] {
        let watched = hideWatched
            ? Set(data.history.filter { WatchRules.isWatched(fraction: $0.progress, duration: $0.video.duration) }.map(\.video.id))
            : []
        return videos.filter { !data.isBlocked($0.channelId) && !watched.contains($0.id) }
    }

    /// Takes one video out of History (and the resume position that went with it).
    func removeFromHistory(_ videoId: String) {
        data.history.removeAll { $0.id == videoId }
        save()
    }

    func clearHistory() {
        data.history.removeAll()
        save()
    }

    func resetRecommendations() {
        neuro.reset()
        sharedNeuro("reset") { try await SharedRecommendations.reset() }
        homeFeed = []
        save()
    }

    /// Swaps in a whole library: importing a backup, or undoing that. Throws, changing nothing, if it can't be saved.
    func replaceLibrary(with newData: LibraryData) throws {
        try dataStore.save(newData)
        data = newData
        homeIsStale = true
        Task { await refreshSubscriptions() }
    }

    private func save() {
        do {
            try dataStore.save(data)
            try brainStore.save(neuro.brain)
        } catch {
            lastError = "Couldn't save your library: \(error.localizedDescription)"
        }
    }
}
