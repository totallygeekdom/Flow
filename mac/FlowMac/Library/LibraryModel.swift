import Foundation
import FlowCore

/// Your subscriptions, watch history and FlowNeuro brain, plus the feeds
/// built from them. Everything is saved to disk after each change.
@MainActor
@Observable
final class LibraryModel {
    private(set) var data: LibraryData
    private(set) var neuro: FlowNeuro

    private(set) var subscriptionFeed: [Video] = []
    private(set) var homeFeed: [Video] = []
    private(set) var isLoadingSubscriptions = false
    private(set) var isLoadingHome = false
    private(set) var lastError: String?
    /// Set after you watch something, so Home refreshes itself next time it appears.
    private(set) var homeIsStale = false

    private let dataStore = JSONFileStore<LibraryData>(filename: "library.json")
    private let brainStore = JSONFileStore<UserBrain>(filename: "brain.json")

    init() {
        data = dataStore.load() ?? LibraryData()
        neuro = FlowNeuro(brain: brainStore.load() ?? UserBrain())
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
            neuro.record(.unsubscribed, video: probe)
        } else {
            data.subscriptions.append(channel)
            data.subscriptions.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            neuro.record(.subscribed, video: probe)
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
        let queries = neuro.discoveryQueries(limit: 3)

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
        let candidates = (subscriptionFeed + found).filter { !watched.contains($0.id) }
        if candidates.isEmpty, !(seeds.isEmpty && queries.isEmpty) {
            lastError = firstError.map { "Couldn't reach YouTube: \($0.localizedDescription)" } ?? "Couldn't reach YouTube."
        }
        homeFeed = Array(neuro.rank(candidates, subscribedChannels: Set(data.subscriptions.map(\.id))).prefix(60))
    }

    // MARK: Watching

    func didStartWatching(_ video: Video) {
        data.recordWatch(video)
        save()
    }

    /// Called when you leave a video. Teaches FlowNeuro how much you liked it.
    func didFinishWatching(_ video: Video, progress: Double, position: Double, description: String?) {
        data.updateProgress(videoId: video.id, progress: progress, position: position)
        // What you just watched changes your recommendations; Home rebuilds when next shown.
        homeIsStale = true
        let watchedSeconds = progress * (video.duration ?? 0)
        if progress < 0.1 && watchedSeconds < 30 {
            neuro.record(.skipped, video: video)
        } else {
            neuro.record(.watched(progress: progress), video: video, description: description)
        }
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

    func toggleLike(_ video: Video, description: String? = nil) {
        if data.toggleLike(video) {
            neuro.record(.liked, video: video, description: description)
            homeIsStale = true
        }
        save()
    }

    func toggleWatchLater(_ video: Video) {
        data.toggleWatchLater(video)
        save()
    }

    func toggleSaved(_ playlist: Playlist) {
        data.toggleSaved(playlist)
        save()
    }

    func notInterested(_ video: Video) {
        neuro.record(.notInterested, video: video)
        homeFeed.removeAll { $0.id == video.id }
        save()
    }

    func clearHistory() {
        data.history.removeAll()
        save()
    }

    func resetRecommendations() {
        neuro.reset()
        homeFeed = []
        save()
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
