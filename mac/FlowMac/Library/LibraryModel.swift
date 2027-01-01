import AppKit
import AppKit
import FlowCore

/// The short message after a menu action, with Undo where Android offers it.
struct ActionToast: Identifiable {
    let id = UUID()
    var message: String
    var undo: (@MainActor () -> Void)?
}

/// A collaboration's channels, to open one or (with `hides`) to pick which to hide.
struct CollaboratorRequest: Identifiable {
    let id = UUID()
    var video: Video
    var hides: Bool
}

/// Your subscriptions, watch history and FlowNeuro brain, plus the feeds
/// built from them. Everything is saved to disk after each change.
/// A request to name a playlist: a new one (optionally starting with `adding`), or `renaming` an existing one.
struct PlaylistNameRequest: Identifiable {
    let id = UUID()
    var renaming: UserPlaylist?
    var adding: Video?
    /// "Add all" from a playlist page into a new one.
    var addingAll: [Video] = []
    /// What the name field of a new playlist starts with.
    var suggested = ""
}

@MainActor
@Observable
final class LibraryModel {
    private(set) var data: LibraryData
    /// Set to ask for a playlist name (new, or renaming); ContentView shows the alert.
    var nameRequest: PlaylistNameRequest?
    /// The video whose Details the window shows.
    var detailsVideo: Video?
    /// The channel whose note a video's menu asked to edit, and the one it asked to start a group with.
    var noteChannel: Channel?
    var newGroupChannel: String?
    var collaboratorRequest: CollaboratorRequest?
    /// The video whose channel you're about to report to AiSList.
    var aiReportVideo: Video?
    var toast: ActionToast?

    private(set) var subscriptionFeed: [Video] = []
    private(set) var isLoadingSubscriptions = false
    private(set) var lastError: String?
    /// What FlowNeuro has learned, read after each change.
    private var sharedTotalInteractions: Int?

    private let dataStore = JSONFileStore<LibraryData>(filename: "library.json")
    /// Writes the library in order, off the main thread: encoding it stalled the window.
    private let writer = DispatchQueue(label: "io.github.aedev.flow.mac.library", qos: .userInitiated)
    /// The Subscriptions screen's data, from Android's code.
    let subscriptions: SubscriptionsModel
    /// Android's AI channel filter.
    let aiList = AiListModel()
    /// Sync listens to these: a change was saved, or a whole library was swapped in.
    var onSaved: (() -> Void)?
    var onReplaced: (() -> Void)?
    /// Set while this library must not be synced with the group it was in: it was replaced, or
    /// there was no readable library at launch. Missing records would read as removals.
    private(set) var mustLeaveSync = false
    private static let mustLeaveKey = "syncMustLeave"

    init() {
        // Quitting waits for a save that's still being written.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [writer] _ in
            writer.sync {}
        }
        let saved = dataStore.load()
        let mustLeave = saved == nil || UserDefaults.standard.bool(forKey: Self.mustLeaveKey)
        // Kept until sync has left, in case the app quits first.
        if mustLeave { UserDefaults.standard.set(true, forKey: Self.mustLeaveKey) }
        mustLeaveSync = mustLeave
        let loaded = saved ?? LibraryData()
        data = loaded
        subscriptions = SubscriptionsModel(library: loaded)
        aiList.follow(loaded.subscriptions.map(\.id))
        // Loading FlowNeuro also moves over anything the old Swift engine learned.
        refreshSharedStats()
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
            data.subscribedDates[channel.id] = nil
            subscriptionFeed.removeAll { $0.channelId == channel.id }
            learn(.unsubscribed, video: probe)
            home.dropChannel(channel.id)
        } else {
            // Newest first, as Android orders them; the screen has its own sort choices.
            data.subscriptions.insert(channel, at: 0)
            data.subscribedDates[channel.id] = .now
            learn(.subscribed, video: probe)
        }
        save()
    }

    func setChannelNote(_ text: String, on channel: Channel) {
        data.setNote(text, on: channel)
        save()
    }

    /// Subscribes to the channels of an import that you don't follow yet, and says how many.
    func addSubscriptions(_ channels: [Channel]) -> Int {
        let new = channels.filter { !data.isSubscribed($0.id) }
        guard !new.isEmpty else { return 0 }
        data.subscriptions.insert(contentsOf: new, at: 0)
        for channel in new { data.subscribedDates[channel.id] = .now }
        save()
        return new.count
    }

    /// Fetches the channels that are due, as Android does, and reads the stored videos for Home.
    func refreshSubscriptions() async {
        guard !isLoadingSubscriptions else { return }
        isLoadingSubscriptions = true
        defer { isLoadingSubscriptions = false }
        subscriptionFeed = await subscriptions.refresh()
    }

    // MARK: Home

    /// Android's Home, run by the shared core.
    let home = HomeModel()

    func showHome() {
        // Android keeps the followed channels' uploads stored; fill them if they haven't loaded yet.
        if subscriptionFeed.isEmpty, !data.subscriptions.isEmpty { Task { await refreshSubscriptions() } }
        home.show(data: data, feed: subscriptionFeed)
        refreshSharedStats()
    }

    /// Passes Home the current library and settings.
    func updateHome() {
        home.update(data: data, feed: subscriptionFeed)
    }

    // MARK: Recommendations

    /// How many videos FlowNeuro has learned from.
    var totalInteractions: Int {
        sharedTotalInteractions ?? 0
    }

    private func learn(_ interaction: Interaction, video: Video, description: String? = nil) {
        // A file on this Mac teaches the recommendations nothing, as on Android.
        guard !LocalMedia.isLocal(video.id) else { return }
        sharedNeuro("record") { try await SharedRecommendations.record(interaction, video: video, description: description) }
    }

    /// Runs `work` on FlowNeuro, then rereads what it shows.
    private func sharedNeuro(_ what: String, _ work: @escaping @Sendable () async throws -> Void) {
        Task {
            do {
                try await work()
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
        if !DeepFlow.blocksWatchHistory { data.recordWatch(video) }
        if !LocalMedia.isLocal(video.id) {
            home.opened(video.id)
            sharedNeuro("open") { try await SharedRecommendations.opened(video) }
        }
        save()
    }

    /// Called when you leave a video: saves how far you got and teaches FlowNeuro, by Android's
    /// rules (see `WatchRules`). `furthest` is the furthest point reached, `position` where you were.
    func didFinishWatching(_ video: Video, furthest: Double, duration: Double, position: Double, description: String?) {
        var progress = duration > 0 ? min(furthest / duration, 1) : 0
        // A finished Short is stored as fully watched.
        if video.isShort, progress >= WatchRules.shortCompleteFraction { progress = 1 }
        if !DeepFlow.blocksWatchHistory {
            data.updateProgress(videoId: video.id, progress: progress, position: position)
            if UserDefaults.standard.bool(forKey: "removeWatchedFromWatchLater"), data.isWatched(video.id) {
                data.watchLater.removeAll { $0.id == video.id }
            }
        }

        let signal = video.isShort
            ? WatchRules.shortSignal(furthest: furthest, duration: duration)
            : WatchRules.videoSignal(furthest: furthest, duration: duration)
        switch signal {
        case .watched(let fraction):
            learn(.watched(progress: fraction), video: video, description: description)
        case .skipped: learn(.skipped, video: video)
        case nil: break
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

    /// `learns` is false for Shorts: Android records no recommendation signal for a Short's like.
    func toggleLike(_ video: Video, description: String? = nil, learns: Bool = true) {
        if data.toggleLike(video) {
            Recap.action("LIKE")
            if learns { learn(.liked, video: video, description: description) }
        }
        save()
    }

    func isDisliked(_ video: Video) -> Bool { data.isDisliked(video.id) }

    func toggleDislike(_ video: Video, description: String? = nil) {
        if data.toggleDislike(video.id) {
            Recap.disliked(video)
            learn(.disliked, video: video, description: description)
        }
        save()
    }

    /// Android's Mark watched: the whole video counts as watched, and FlowNeuro learns only
    /// the part you actually played (from 20%).
    func setWatched(_ watched: Bool, video: Video) {
        let played = watchedFraction(video.id)
        if watched, played >= 0.2 { learn(.watched(progress: played), video: video) }
        data.setWatched(watched, video: video)
        if watched && UserDefaults.standard.bool(forKey: "removeWatchedFromWatchLater") {
            data.watchLater.removeAll { $0.id == video.id }
        }
        save()
        if watched { home.markedWatched(video.id) }
    }

    func setNote(_ text: String, on video: Video) {
        data.setNote(text, on: video)
        save()
    }

    func editNote(_ note: Note, to text: String) {
        data.editNote(note, to: text)
        save()
    }

    func deleteNotes(_ notes: [Note]) {
        data.deleteNotes(notes)
        save()
    }

    func restoreNotes(_ notes: [Note]) {
        data.restoreNotes(notes)
        save()
    }

    /// Saves a comment, or forgets it when it's saved already.
    func toggleSavedComment(_ comment: Comment, on target: SavedCommentTarget) {
        if data.hasSavedComment(comment.id) {
            data.removeSavedComment(comment.id)
        } else {
            // Android says where it went the first time.
            if data.savedComments.isEmpty { announce("Comment saved on this Mac only") }
            data.restoreSavedComments([.saving(comment, on: target)])
        }
        save()
    }

    func removeSavedComment(_ comment: SavedComment) {
        data.removeSavedComment(comment.id)
        save()
        announce("Comment removed") { [weak self] in
            self?.data.restoreSavedComments([comment])
            self?.save()
        }
    }

    func orderNotes(_ notes: [Note]) {
        data.orderNotes(notes)
        save()
    }

    func toggleWatchLater(_ video: Video) {
        if data.toggleWatchLater(video) { Recap.action("SAVE") }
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
        PlaylistCovers.delete(id)
        save()
    }

    func editPlaylist(_ id: String, name: String, description: String) {
        data.editPlaylist(id, name: name, description: description)
        save()
    }

    func setPlaylistCover(_ id: String, _ cover: URL?) {
        data.setPlaylistCover(id, cover)
        // A picture copied in earlier isn't needed once another cover is chosen.
        if cover?.isFileURL != true { PlaylistCovers.delete(id) }
        save()
    }

    func orderPlaylists(_ ids: [String]) {
        data.orderPlaylists(ids)
        save()
    }

    func orderSavedPlaylists(_ ids: [String]) {
        data.orderSavedPlaylists(ids)
        save()
    }

    func refreshSaved(_ playlist: Playlist) {
        let before = data.savedPlaylists
        data.refreshSaved(playlist)
        if data.savedPlaylists != before { save() }
    }

    func toggleSavedShort(_ video: Video) {
        data.toggleSavedShort(video)
        save()
    }

    func togglePlaylistMembership(_ video: Video, in id: String) {
        data.togglePlaylistMembership(video, in: id)
        save()
    }

    /// Adds the videos a playlist doesn't have yet, in order.
    func addToPlaylist(_ videos: [Video], to id: String) {
        data.addToPlaylist(videos, id: id)
        save()
    }

    /// Puts `videos` in a new playlist; with `deletingOriginals`, the playlists they came from go,
    /// and Undo brings those back.
    func mergePlaylists(_ sources: Set<String>, videos: [Video], named name: String, deletingOriginals: Bool) {
        let id = data.createPlaylist(named: name)
        data.addToPlaylist(videos, id: id)
        let owned = deletingOriginals ? data.userPlaylists.filter { sources.contains($0.id) } : []
        let saved = deletingOriginals ? data.savedPlaylists.filter { sources.contains($0.id) } : []
        if deletingOriginals {
            data.userPlaylists.removeAll { sources.contains($0.id) }
            data.savedPlaylists.removeAll { sources.contains($0.id) }
        }
        save()
        let added = "Added \(videos.count) video\(videos.count == 1 ? "" : "s") to “\(name)”"
        guard !owned.isEmpty || !saved.isEmpty else { return announce(added) }
        announce(added + " and deleted the originals") { [weak self] in
            guard let self else { return }
            data.userPlaylists += owned.filter { gone in !self.data.userPlaylists.contains { $0.id == gone.id } }
            data.savedPlaylists += saved.filter { !self.data.isSaved($0.id) }
            save()
        }
    }

    func removeFromPlaylist(_ videoIds: Set<String>, from id: String) {
        data.removeFromPlaylist(videoIds, id: id)
        save()
    }

    /// Keeps your own order; `videoIds` is the whole playlist in its new order.
    func reorderPlaylist(_ id: String, videoIds: [String]) {
        data.reorderPlaylist(id, videoIds: videoIds)
        save()
    }

    func toggleSaved(_ playlist: Playlist) {
        data.toggleSaved(playlist)
        save()
    }

    /// For Shorts, which have their own button; cards and menus use `menuNotInterested`.
    func notInterested(_ video: Video) {
        learn(.notInterested, video: video)
        Recap.action("NOT_INTERESTED")
        home.notInterested(video)
        save()
    }

    /// Hides a channel everywhere: Home, Subscriptions and related lists.
    func blockChannel(_ channel: Channel) {
        data.blockChannel(channel)
        Recap.action("BLOCK_CHANNEL")
        home.dropChannel(channel.id)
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

    func restoreHistory(_ entry: HistoryEntry) {
        data.restoreHistory(entry)
        save()
    }

    func clearShortsHistory() {
        data.clearShortsHistory()
        save()
    }

    func clearHistory() {
        data.history.removeAll()
        save()
    }

    func resetRecommendations() async {
        do {
            try await SharedRecommendations.reset()
            try await SharedRecommendations.clearNeighbours()
        } catch {
            print("Shared FlowNeuro: reset failed: \(error)")
        }
        // Android offers first-run setup again. The Mac still skips it on a copy that is in use.
        UserDefaults.standard.removeObject(forKey: "onboardingDone")
        UserDefaults.standard.removeObject(forKey: "onboardingStarted")
        refreshSharedStats()
        save()
        home.refresh()
    }

    /// Swaps in a whole library: importing a backup, or undoing that. Throws, changing nothing, if it can't be saved.
    func replaceLibrary(with newData: LibraryData) throws {
        // Blocks sync before the new library can be read by it.
        let blocked = mustLeaveSync
        mustLeaveSync = true
        UserDefaults.standard.set(true, forKey: Self.mustLeaveKey)
        do {
            try writer.sync { try dataStore.save(newData) }
        } catch {
            if !blocked { didLeaveSync() }
            throw error
        }
        data = newData
        onReplaced?()
        subscriptions.sync(data)
        aiList.follow(data.subscriptions.map(\.id))
        updateHome()
        home.refresh()
        Task { await refreshSubscriptions() }
    }

    // MARK: Sync

    /// The library as sync sends it, or nil when it must not be synced.
    func syncRecords() async -> [String: [String]]? {
        guard !mustLeaveSync else { return nil }
        let records = await Self.encoded(data)
        // It may have been replaced while it was being written out.
        return mustLeaveSync ? nil : records
    }

    /// Writing a large library out as records takes long enough to stall the app, so it is done off the main actor.
    private nonisolated static func encoded(_ library: LibraryData) async -> [String: [String]] {
        await Task.detached(priority: .utility) { LibraryRecords.records(from: library) }.value
    }

    /// Takes in what sync merged and returns what the library now holds. It is saved before this
    /// returns: sync then counts these records as held, so one missing later reads as removed.
    func applySynced(_ merged: [String: [String]]) async throws -> [String: [String]]? {
        guard !mustLeaveSync else { return nil }
        var next = data
        LibraryRecords.apply(merged, to: &next)
        try writer.sync { try dataStore.save(next) }
        data = next
        subscriptions.sync(data)
        aiList.follow(data.subscriptions.map(\.id))
        updateHome()
        return await Self.encoded(data)
    }

    /// Keeps a copy of the library as it was before linking, in "Before Sync" beside it.
    func copyBeforeSync() throws {
        let folder = dataStore.url.deletingLastPathComponent()
        // Saving the library itself too, so there is one to find at the next launch.
        try writer.sync {
            try LibraryCopy.beforeSync(data, in: folder)
            try dataStore.save(data)
        }
        // A new membership has no record of what was synced, so nothing can read as removed.
        didLeaveSync()
    }

    func didLeaveSync() {
        mustLeaveSync = false
        UserDefaults.standard.removeObject(forKey: Self.mustLeaveKey)
    }

    // MARK: Imports from other apps

    /// Adds another app's data. Throws, changing nothing, if it can't be saved.
    ///
    /// Not `replaceLibrary`: nothing already here is swapped out, so sync carries it as changes.
    func add(_ imported: ImportedData) throws -> ImportSummary {
        var next = data
        let summary = next.add(imported)
        try writer.sync { try dataStore.save(next) }
        data = next
        subscriptions.sync(data)
        aiList.follow(data.subscriptions.map(\.id))
        updateHome()
        home.refresh()
        Task { await refreshSubscriptions() }
        onSaved?()
        return summary
    }

    /// Videos already looked up since the app opened.
    private var detailsAttempted: Set<String> = []
    private var isFillingDetails = false

    /// Looks up playlist videos saved without a title, and likes without a channel, as Android does
    /// when you open the list: 50 at a time, five between pauses.
    func fillInDetails(of videos: [Video], likes: Bool) {
        let stubs = videos.filter { ($0.title.isEmpty || (likes && $0.channelId == nil)) && !detailsAttempted.contains($0.id) }
            .prefix(50).map(\.id)
        guard !stubs.isEmpty, !isFillingDetails else { return }
        isFillingDetails = true
        detailsAttempted.formUnion(stubs)
        Task {
            defer { isFillingDetails = false }
            for start in stride(from: 0, to: stubs.count, by: 5) {
                var found: [String: MissingVideoDetails] = [:]
                for id in stubs[start..<min(start + 5, stubs.count)] {
                    found[id] = await SharedVideoDetails.look(up: id)
                }
                if !found.isEmpty {
                    data.fillIn(found)
                    save()
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    // MARK: The video menu, as Android's quick actions: each says what it did, with Undo

    func announce(_ message: String, undo: (@MainActor () -> Void)? = nil) {
        toast = ActionToast(message: message, undo: undo)
    }

    /// Puts a link on the clipboard and says so, in Android's words.
    func copyLink(_ link: String, atTime: Bool = false) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        announce(atTime ? "Link with timestamp copied" : "Link copied")
    }

    /// For a link something else put on the clipboard, such as the share menu's Copy.
    func announceLinkCopied() { announce("Link copied") }

    /// Teaches FlowNeuro something that may be taken back.
    private func teach(_ work: @escaping @Sendable () async throws -> SharedRecommendations.Lesson)
        -> Task<SharedRecommendations.Lesson?, Never> {
        Task {
            do {
                let lesson = try await work()
                refreshSharedStats()
                return lesson
            } catch {
                print("Shared FlowNeuro: learning failed: \(error)")
                return nil
            }
        }
    }

    private func unteach(_ lesson: Task<SharedRecommendations.Lesson?, Never>?) {
        guard let lesson else { return }
        sharedNeuro("undo") {
            if let taught = await lesson.value { try await SharedRecommendations.revert(taught) }
        }
    }

    func menuToggleWatchLater(_ video: Video) {
        let before = data.watchLater
        toggleWatchLater(video)
        announce(isInWatchLater(video) ? "Added to Watch Later" : "Removed from Watch Later") { [weak self] in
            self?.data.watchLater = before
            self?.save()
        }
    }

    func menuToggleSubscription(_ channel: Channel) {
        toggleSubscription(channel)
        let subscribed = isSubscribed(channel.id)
        announce(subscribed ? "Subscribed to \(channel.name)" : "Unsubscribed from \(channel.name)") { [weak self] in
            if self?.isSubscribed(channel.id) == subscribed { self?.toggleSubscription(channel) }
        }
    }

    func menuBlockChannel(_ channel: Channel) {
        guard !data.isBlocked(channel.id) else { return }
        blockChannel(channel)
        announce("\(channel.name) won’t appear in your feed") { [weak self] in
            self?.unblockChannel(channel.id)
            Recap.actionUndone("BLOCK_CHANNEL")
        }
    }

    func menuNotInterested(_ video: Video) {
        let lesson = teach { try await SharedRecommendations.turnDown(video) }
        Recap.action("NOT_INTERESTED")
        home.notInterested(video)
        announce("Got it! You’ll see less content like this.") { [weak self] in
            self?.unteach(lesson)
            Recap.actionUndone("NOT_INTERESTED")
            self?.home.restored(video.id)
        }
    }

    /// Android's "Mark as repetitive": FlowNeuro rests the video's subject for a week.
    func menuRepetitive(_ video: Video) {
        let lesson = teach { try await SharedRecommendations.rest(video) }
        home.markedWatched(video.id)   // only hides it from the feed
        Task {
            let subject = await lesson.value?.subject
            announce(subject.map { "Less of “\($0)” for a week" } ?? "Got it. Less of this for a week.") { [weak self] in
                self?.unteach(lesson)
                self?.home.restored(video.id)
            }
        }
    }

    /// "I want more like this": a like for FlowNeuro, not added to Liked.
    func menuInterested(_ video: Video) {
        let lesson = teach { try await SharedRecommendations.like(video) }
        announce("Got it! You’ll see more content like this.") { [weak self] in self?.unteach(lesson) }
    }

    func menuSetWatched(_ watched: Bool, video: Video) {
        let played = watchedFraction(video.id)
        let index = data.history.firstIndex { $0.id == video.id }
        let entry = index.map { data.history[$0] }
        // As on Android, FlowNeuro learns only the part you actually played.
        let lesson = watched && played >= 0.2 && !LocalMedia.isLocal(video.id)
            ? teach { try await SharedRecommendations.watched(video, played: played) } : nil
        data.setWatched(watched, video: video)
        let later = data.watchLater
        let leaves = watched && UserDefaults.standard.bool(forKey: "removeWatchedFromWatchLater")
        if leaves { data.watchLater.removeAll { $0.id == video.id } }
        save()
        if watched { home.markedWatched(video.id) }
        announce(watched ? "Marked as watched" : "Marked as unwatched") { [weak self] in
            guard let self else { return }
            if leaves { data.watchLater = later }
            data.history.removeAll { $0.id == video.id }
            if let entry, let index { data.history.insert(entry, at: min(index, data.history.count)) }
            save()
            unteach(lesson)
            if watched { home.restored(video.id) }
        }
    }

    /// The order of the lists of playlists, Android's "playlist_list_order".
    var listOrder = UserDefaults.standard.string(forKey: "playlistListOrder")
        .flatMap(PlaylistListOrder.init) ?? .newest {
        didSet { UserDefaults.standard.set(listOrder.rawValue, forKey: "playlistListOrder") }
    }

    func removeFromWatchLater(_ ids: Set<String>) {
        let before = data.watchLater
        data.watchLater.removeAll { ids.contains($0.id) }
        save()
        announce("Removed from Watch Later") { [weak self] in
            self?.data.watchLater = before
            self?.save()
        }
    }

    func orderWatchLater(_ ids: [String]) {
        let byId = Dictionary(data.watchLater.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        data.watchLater = ids.compactMap { byId[$0] }
        save()
    }

    func removeLikes(_ ids: Set<String>) {
        let before = data.liked
        data.liked.removeAll { ids.contains($0.id) }
        save()
        announce("Removed from Liked Videos") { [weak self] in
            self?.data.liked = before
            self?.save()
        }
    }

    /// Android's "Remove watched videos" for Watch Later, off unless turned on.
    func sweepWatchLater() {
        guard UserDefaults.standard.bool(forKey: "removeWatchedFromWatchLater") else { return }
        let watched = Set(data.watchLater.map(\.id).filter(data.isWatched))
        guard !watched.isEmpty else { return }
        let before = data.watchLater
        data.watchLater.removeAll { watched.contains($0.id) }
        save()
        announce("Removed \(watched.count) watched video\(watched.count == 1 ? "" : "s")") { [weak self] in
            self?.data.watchLater = before
            self?.save()
        }
    }

    /// Android's playlist import: each file becomes a new playlist, or adds to Watch Later, Liked
    /// Videos or Saved Shorts when it holds one of those.
    func importPlaylists(_ urls: [URL]) {
        var imported: [(name: String, count: Int)] = []
        var failure: String?
        // Each new playlist takes the next older time, so sorting by newest keeps the saved order.
        var created = Foundation.Date.now
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let texts = try? PlaylistFiles.texts(in: url) else {
                failure = "Couldn't read that file"
                continue
            }
            for text in texts.files {
                let read = SharedEngine.readPlaylistFile(text)
                guard let file = read.file else {
                    failure = read.tooNew ? "That file is from a newer Flow" : "That isn't a playlist file"
                    continue
                }
                // As on Android, an empty playlist is only kept as part of a whole library.
                if file.videos.isEmpty && (!file.kind.isEmpty || !texts.inArchive) {
                    failure = "That playlist has no videos"
                    continue
                }
                imported.append(add(file, createdAt: created))
                created.addTimeInterval(-0.001)
            }
        }
        save()
        if imported.count > 1 {
            announce("Imported \(imported.count) playlists")
        } else if let only = imported.first {
            announce("Imported \(only.count) videos into \(only.name)")
        } else if let failure {
            announce(failure)
        }
    }

    private func add(_ file: PlaylistFileContents, createdAt: Foundation.Date) -> (name: String, count: Int) {
        func missing(from list: [Video]) -> [Video] {
            let known = Set(list.map(\.id))
            return file.videos.filter { !known.contains($0.id) }
        }
        switch file.kind {
        case "watch_later":
            let new = missing(from: data.watchLater)
            data.watchLater += new
            return ("Watch Later", new.count)
        case "liked":
            let new = missing(from: data.liked)
            data.liked += new
            return ("Liked Videos", new.count)
        case "saved_shorts":
            let id = data.savedShortsPlaylist?.id ?? data.createPlaylist(named: LibraryData.savedShortsName)
            let new = missing(from: data.savedShortsPlaylist?.videos ?? []).map { video in
                var short = video
                short.isShort = true
                return short
            }
            data.addToPlaylist(new, id: id)
            return (LibraryData.savedShortsName, new.count)
        default:
            let playlist = UserPlaylist(name: file.name.isEmpty ? "Imported playlist" : file.name,
                                        videos: file.videos, createdAt: createdAt)
            var described = playlist
            described.description = file.about.isEmpty ? nil : file.about
            data.userPlaylists.insert(described, at: 0)
            return (described.name, file.videos.count)
        }
    }

    /// Every playlist of yours, Watch Later, Liked Videos and Saved Shorts, as Android names them.
    var exportablePlaylists: [(name: String, text: String)] {
        let shorts = data.savedShortsPlaylist
        let lists: [(name: String, kind: String, videos: [Video])] = [
            ("Watch later", "watch_later", data.watchLater),
            ("Liked videos", "liked", data.liked),
            ("Saved Shorts", "saved_shorts", shorts?.videos ?? []),
        ].filter { !$0.videos.isEmpty }
        let fixed = lists.map { list in
            (name: list.name, text: SharedEngine.playlistExportText(
                name: list.name, description: "", kind: list.kind, videos: list.videos))
        }
        return fixed + data.userPlaylists.filter { $0.id != shorts?.id }.map { playlist in
            (name: playlist.name, text: SharedEngine.playlistExportText(
                name: playlist.name, description: playlist.description ?? "", kind: "", videos: playlist.videos))
        }
    }

    /// Takes videos out of one of your playlists; Undo puts them back where they were.
    func removeWithUndo(_ videoIds: Set<String>, from id: String) {
        guard let before = data.userPlaylists.first(where: { $0.id == id })?.videos else { return }
        removeFromPlaylist(videoIds, from: id)
        announce("Removed from playlist") { [weak self] in
            self?.addToPlaylist(before.filter { videoIds.contains($0.id) }, to: id)
            self?.reorderPlaylist(id, videoIds: before.map(\.id))
        }
    }

    func unsaveShort(_ video: Video) {
        guard let playlist = data.savedShortsPlaylist, playlist.contains(video.id) else { return }
        removeWithUndo([video.id], from: playlist.id)
        toast?.message = "Short unsaved"
    }

    private func save() {
        subscriptions.sync(data)
        aiList.follow(data.subscriptions.map(\.id))
        writer.async { [weak self, dataStore, data] in
            do {
                try dataStore.save(data)
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.lastError = "Couldn't save your library: \(message)" }
            }
        }
        updateHome()
        onSaved?()
    }
}
