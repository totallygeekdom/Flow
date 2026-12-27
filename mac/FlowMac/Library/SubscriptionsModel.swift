import AppKit
import FlowCore
import FlowShared

/// The Subscriptions screen's data. Everything is worked out by Android's own code
/// (FlowSubscriptions in mac/SharedCore): the feed and its refreshes, the filters, sorting,
/// pins and groups. This hands it your library and turns what comes back into Swift values.
@MainActor
@Observable
final class SubscriptionsModel {
    struct ChannelItem: Identifiable, Hashable {
        var channel: CoreChannel
        var hasNewUploads = false
        var isPinned = false
        var hidesShorts = false
        var id: String { channel.id }
    }

    struct Group: Identifiable, Hashable {
        var name: String
        var channelIds: [String]
        var isUngrouped: Bool
        var isHidden: Bool
        var isInAll: Bool
        var id: String { name }
    }

    struct State {
        /// Every subscription, in the chosen sort order.
        var channels: [ChannelItem] = []
        /// Pinned channels first, then the rest, as many as Android's row holds.
        var quickAccess: [ChannelItem] = []
        var pinnedCount = 0
        var videos: [CoreVideo] = []
        var shorts: [CoreVideo] = []
        /// What a card says on its thumbnail: "LIVE" or "UPCOMING".
        var badges: [String: String] = [:]
        var chips: [Group] = []
        var groups: [Group] = []
        var selectedChip: String?
        var showsAllChip = true
        var showsPostsChip = true
        var showsShortsShelf = true
        var isGrid = true
        var sortMode = "DEFAULT"
        var isLoading = false
        var isChecking = false
        var processedChannels = 0
        var totalChannels = 0
        var lastRefreshText: String?
        var lastRefreshVideoCount = 0
        var showsVideoCount = true
        var failedChannelNames: [String] = []
        var hasHeldVideos = false
        var refreshesWhenOpened = true
        /// The channels Posts reads under the selected chip; nil for every one.
        var postsScope: [String]?
    }

    private(set) var state = State()

    private var engine: FlowSubscriptions { FlowSubscriptions.shared }
    private var observer: SharedSubscriptionsObserver?
    private var feedVersion: Int32 = -1
    private var feedTask: Task<Void, Never>?
    private var pushed = LibraryData()
    /// Each hand-over waits for the one before, so an older library can't land last.
    private var handOver: Task<Void, Never>?
    private var visible: Set<String> = []
    private var visibleReport: Task<Void, Never>?

    init(library: LibraryData) {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/Subscriptions", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        engine.start(directory: directory.path)
        sync(library, everything: true)
        observer = engine.observe { [weak self] shared in
            // The main queue keeps the order the states were sent in.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(shared) } }
        }
        // The shared code rereads a setting when it is told one changed.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            FlowSubscriptions.shared.settingsChanged()
        }
    }

    // MARK: Handing the library over

    /// Call whenever the library changed; only what differs is passed on.
    func sync(_ library: LibraryData, everything: Bool = false) {
        let before = pushed
        pushed = library
        if everything || library.blockedChannels != before.blockedChannels {
            engine.setBlockedChannels(channelIds: library.blockedChannels.map(\.id))
        }
        if everything || library.shortsHiddenChannels != before.shortsHiddenChannels {
            engine.setShortsHiddenChannels(channelIds: library.shortsHiddenChannels.map(\.id))
        }
        if everything || library.history != before.history {
            engine.setHistory(watched: library.history.map(Self.watch))
        }
        let subscriptions = everything || library.subscriptions != before.subscriptions
        let added = Set(library.unplayableVideoIds).subtracting(everything ? [] : before.unplayableVideoIds)
        let removed = Set(before.unplayableVideoIds).subtracting(library.unplayableVideoIds)
        guard subscriptions || !added.isEmpty || !removed.isEmpty else { return }
        let previous = handOver
        handOver = Task {
            await previous?.value
            do {
                if subscriptions {
                    try await engine.setSubscriptions(channels: library.subscriptions.map {
                        SharedSubscription(id: $0.id, name: $0.name, thumbnailUrl: $0.thumbnailURL?.absoluteString ?? "")
                    })
                }
                if !added.isEmpty { try await engine.addUnplayable(videoIds: Array(added)) }
                if !removed.isEmpty { try await engine.removeUnplayable(videoIds: Array(removed)) }
            } catch {
                print("Subscriptions: couldn't hand over the library: \(error)")
            }
        }
    }

    func setDownloaded(_ videoIds: [String]) {
        engine.setDownloaded(videoIds: videoIds)
    }

    private static func watch(_ entry: HistoryEntry) -> SharedWatch {
        // Some videos have no known length; the share watched still says whether they're finished.
        let duration = (entry.video.duration ?? 1_000) * 1_000
        return SharedWatch(
            videoId: entry.id,
            channelId: entry.video.channelId ?? "",
            positionMs: Int64(entry.progress * duration),
            durationMs: Int64(duration),
            watchedAtMs: Int64(entry.watchedAt.timeIntervalSince1970 * 1_000),
            isShort: entry.video.isShort
        )
    }

    /// Returns once the shared code has the library as it is now.
    func handedOver() async { await handOver?.value }

    // MARK: Loading

    /// The screen appeared, or three minutes passed on it: fetch what has gone stale.
    func screenShown() async {
        await handOver?.value
        engine.screenShown()
    }

    /// Fetches the channels that are due and returns the stored videos (no Shorts), for Home.
    func refresh(force: Bool = false) async -> [CoreVideo] {
        await handOver?.value
        do {
            try await engine.refreshNow(force: force)
        } catch {
            print("Subscriptions: refresh failed: \(error)")
        }
        let stored = try? await engine.storedVideos()
        return (stored ?? []).map(Self.video)
    }

    func refreshEverything() { engine.refresh() }
    func showNewVideos() { engine.showNewVideos() }
    func retryFailedChannels() { engine.retryFailedChannels() }
    func dismissFailedChannels() { engine.dismissFailedChannels() }

    func copyFailureReport() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let report = engine.failureReport(deviceInfo: "Flow Mac \(version)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }

    // MARK: Screen choices

    func selectGroup(_ name: String?) { engine.selectGroup(name: name) }
    func togglePin(_ channelId: String) { engine.togglePin(channelId: channelId) }
    func setPinnedOrder(_ channelIds: [String]) { engine.setPinnedOrder(channelIds: channelIds) }
    func toggleViewMode() { engine.toggleViewMode() }
    func setSortMode(_ mode: String) { engine.setSortMode(mode: mode) }
    func channelOpened(_ channelId: String) { engine.channelOpened(channelId: channelId) }

    /// Rows coming and going; the ones left on screen get their missing lengths looked up.
    func setVisible(_ videoId: String, _ isVisible: Bool) {
        if isVisible { visible.insert(videoId) } else { visible.remove(videoId) }
        visibleReport?.cancel()
        visibleReport = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { engine.setVisibleVideos(videoIds: Array(visible)) }
        }
    }

    func screenHidden() {
        visible = []
        visibleReport?.cancel()
        engine.setVisibleVideos(videoIds: [])
    }

    /// What the Shorts player plays after a click on the shelf.
    func shortsQueue(startingAt videoId: String) async -> [CoreVideo] {
        let queue = try? await engine.shortsQueue(startVideoId: videoId)
        return (queue ?? []).map(Self.video)
    }

    /// Older reels from your subscriptions, once the shelf's queue runs out.
    func olderShorts(restart: Bool) async throws -> (shorts: [CoreVideo], exhausted: Bool) {
        let page = try await engine.olderShorts(restart: restart)
        return (page.shorts.map(Self.video), page.exhausted)
    }

    // MARK: Import

    /// The channels in a NewPipe export, looked up on YouTube.
    func readNewPipeExport(_ json: String, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> [CoreChannel] {
        let channels = try await engine.readNewPipeExport(json: json) { done, total in
            progress(Int(truncating: done), Int(truncating: total))
        }
        return channels.map { CoreChannel(id: $0.id, name: $0.name, thumbnailURL: URL(string: $0.thumbnailUrl)) }
    }

    // MARK: Backups

    /// Android's NewPipe export of your subscriptions, and how many channels NewPipe can't open.
    static func newPipeExport(_ channels: [CoreChannel]) -> (json: String, skipped: Int) {
        let info = Bundle.main.infoDictionary
        let export = FlowSubscriptions.shared.exportNewPipe(
            channels: channels.map {
                SharedSubscription(id: $0.id, name: $0.name, thumbnailUrl: $0.thumbnailURL?.absoluteString ?? "")
            },
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "1.0",
            appVersionInt: Int32(info?["CFBundleVersion"] as? String ?? "") ?? 1)
        return (export.json, Int(export.skipped))
    }

    static func groupsJSON() async throws -> String { try await FlowSubscriptions.shared.groupsJson() }

    static func restoreGroups(_ json: String, replace: Bool) async throws {
        try await FlowSubscriptions.shared.restoreGroups(json: json, replace: replace)
    }

    // MARK: Groups

    func createGroup(_ name: String, channelIds: [String], inAll: Bool) {
        engine.createGroup(name: name, channelIds: channelIds, inAll: inAll)
    }

    func updateGroup(_ oldName: String, name: String, channelIds: [String], inAll: Bool) {
        engine.updateGroup(oldName: oldName, newName: name, channelIds: channelIds, inAll: inAll)
    }

    func deleteGroup(_ name: String) { engine.deleteGroup(name: name) }
    func setGroupHidden(_ name: String, _ hidden: Bool) { engine.setGroupHidden(name: name, hidden: hidden) }
    func setGroupOrder(_ names: [String]) { engine.setGroupOrder(names: names) }

    // MARK: Posts

    /// Eight channels' recent posts; `next` is nil after the last round.
    func posts(scope: [String]?, round: Int) async throws -> (posts: [ChannelPost], next: Int?, allFailed: Bool) {
        let result = try await engine.postsRound(scope: scope, round: Int32(round))
        let next = result.nextRound < 0 ? nil : Int(result.nextRound)
        return (result.posts.map(SharedEngine.post(from:)), next, result.allFailed)
    }

    func forgetCachedPosts() { engine.forgetCachedPosts() }

    // MARK: From the shared code

    private nonisolated static func video(_ shared: SharedFeedVideo) -> CoreVideo {
        var video = SharedEngine.video(from: shared.video)
        if shared.publishedAtMs > 0 {
            video.publishedAt = Date(timeIntervalSince1970: Double(shared.publishedAtMs) / 1_000)
        }
        return video
    }

    private struct Feed: Sendable {
        var videos: [CoreVideo]
        var shorts: [CoreVideo]
        var badges: [String: String]

        func put(into state: inout State) {
            state.videos = videos
            state.shorts = shorts
            state.badges = badges
        }
    }

    private nonisolated static func feed(_ videos: [SharedFeedVideo], _ shorts: [SharedFeedVideo]) -> Feed {
        Feed(
            videos: videos.map(video),
            shorts: shorts.map(video),
            badges: Dictionary(
                (videos + shorts).compactMap { row in
                    row.isUpcoming ? (row.video.id, "UPCOMING") : row.video.isLive ? (row.video.id, "LIVE") : nil
                },
                uniquingKeysWith: { first, _ in first }
            )
        )
    }

    /// Off the main thread: a whole feed converted on it, each time a refresh added to it, stopped
    /// whatever was moving on screen (the sidebar sliding, measured on the Mac).
    private func convertFeed(_ videos: [SharedFeedVideo], _ shorts: [SharedFeedVideo]) {
        let converting = Task.detached(priority: .userInitiated) { Self.feed(videos, shorts) }
        let previous = feedTask
        feedTask = Task {
            let feed = await converting.value
            // In the order they were sent.
            await previous?.value
            var next = state
            feed.put(into: &next)
            state = next
        }
    }

    private func apply(_ shared: SharedSubscriptionsState) {
        var next = state
        if shared.feedVersion != feedVersion {
            feedVersion = shared.feedVersion
            // The first feed goes in with everything else, so the screen never shows as empty.
            if next.videos.isEmpty && next.shorts.isEmpty && feedTask == nil {
                Self.feed(shared.videos, shared.shorts).put(into: &next)
            } else {
                convertFeed(shared.videos, shared.shorts)
            }
        }
        func item(_ channel: SharedSubscribedChannel) -> ChannelItem {
            ChannelItem(
                channel: CoreChannel(id: channel.id, name: channel.name, thumbnailURL: URL(string: channel.thumbnailUrl)),
                hasNewUploads: channel.hasNewUploads,
                isPinned: channel.isPinned,
                hidesShorts: channel.hidesShorts
            )
        }
        func group(_ group: SharedSubscriptionGroup) -> Group {
            Group(name: group.name, channelIds: group.channelIds, isUngrouped: group.isUngrouped,
                  isHidden: group.isHidden, isInAll: group.isInAll)
        }
        next.channels = shared.channels.map(item)
        next.quickAccess = shared.quickAccess.map(item)
        next.pinnedCount = Int(shared.pinnedCount)
        next.chips = shared.chips.map(group)
        next.groups = shared.groups.map(group)
        next.selectedChip = shared.selectedChip
        next.showsAllChip = shared.showsAllChip
        next.showsPostsChip = shared.showsPostsChip
        next.showsShortsShelf = shared.showsShortsShelf
        next.isGrid = shared.isFullWidthView
        next.sortMode = shared.sortMode
        next.isLoading = shared.isLoading
        next.isChecking = shared.isChecking
        next.processedChannels = Int(shared.processedChannels)
        next.totalChannels = Int(shared.totalChannels)
        next.lastRefreshText = shared.lastRefreshText
        next.lastRefreshVideoCount = Int(shared.lastRefreshVideoCount)
        next.showsVideoCount = shared.showsVideoCount
        next.failedChannelNames = shared.failedChannelNames
        next.hasHeldVideos = shared.hasHeldVideos
        next.refreshesWhenOpened = shared.refreshesWhenOpened
        next.postsScope = shared.postsScope
        state = next
    }
}
