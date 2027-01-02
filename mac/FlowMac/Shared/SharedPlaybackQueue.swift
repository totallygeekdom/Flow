import Foundation
import Observation
import FlowCore
import FlowShared

/// The video queue. The rules (order, shuffle, loop, what plays next, what Previous returns to) are
/// Android Flow's own Kotlin, through `SharedQueue`. This keeps the videos themselves, loads the
/// rest of a long playlist, and publishes what the screens show.
@MainActor
@Observable
final class PlaybackQueue {
    /// Loads the page of a playlist that `token` points at.
    typealias PageLoader = (_ token: String) async throws -> (videos: [CoreVideo], continuation: String?)

    /// The repeat button's three states, as on Android.
    enum Repeat { case off, all, one }

    private(set) var videos: [CoreVideo] = []
    private(set) var currentIndex = -1
    private(set) var title: String?
    /// The list of yours the queue was started from, if it was one; set by whoever starts it.
    var source: LocalList?
    private(set) var isLooping = false
    private(set) var isShuffled = false
    /// A playlist shows its queue from the first video; one you built, from its second.
    private(set) var isVisible = false
    private(set) var hasNext = false
    private(set) var hasPrevious = false
    /// The video the "Next" card names.
    private(set) var nextShownIndex: Int?
    private(set) var canGoBackInHistory = false

    @ObservationIgnored private let queue = SharedQueue()
    @ObservationIgnored private var known: [String: CoreVideo] = [:]
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var loader: PageLoader?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// Load the next page once this many videos or fewer are left (Android's lookahead).
    private static let lookahead = 10

    var currentId: String? { queue.currentId }
    var currentVideo: CoreVideo? { queue.currentId.flatMap { known[$0] } }
    var nextShown: CoreVideo? {
        guard let index = nextShownIndex, videos.indices.contains(index) else { return nil }
        return videos[index]
    }

    /// Replaces the queue with a playlist and returns the video to start with.
    func set(_ list: [CoreVideo], startIndex: Int, title: String?, shuffle: Bool,
             continuation: String? = nil, loader: PageLoader? = nil) -> CoreVideo? {
        remember(list)
        source = nil
        let start = queue.setQueue(ids: list.map(\.id), startIndex: Int32(startIndex), title: title, shuffle: shuffle)
        loading?.cancel()
        loading = nil
        token = continuation
        self.loader = loader
        queue.morePending = continuation != nil && loader != nil && !list.isEmpty
        publish()
        return start.flatMap { known[$0] }
    }

    /// Plays right after the current video. Returns the video if it has to be started now,
    /// because nothing was playing.
    func playNext(_ video: CoreVideo, playing: CoreVideo?) -> CoreVideo? {
        remember([video] + [playing].compactMap { $0 })
        let outcome = queue.addNext(id: video.id, playingId: playing?.id)
        publish()
        return outcome == SharedQueueAdd.start ? video : nil
    }

    /// Adds to the end of the queue. Returns the video if it has to be started now.
    func add(_ video: CoreVideo, playing: CoreVideo?) -> CoreVideo? {
        remember([video] + [playing].compactMap { $0 })
        let outcome = queue.append(id: video.id, playingId: playing?.id)
        publish()
        return outcome == SharedQueueAdd.start ? video : nil
    }

    func move(to index: Int) -> CoreVideo? {
        let id = queue.moveTo(index: Int32(index))
        publish()
        return id.flatMap { known[$0] }
    }

    func movePrevious() -> CoreVideo? {
        let id = queue.movePrevious()
        publish()
        return id.flatMap { known[$0] }
    }

    /// Moves on, first waiting for the playlist's next page if the loaded part has run out.
    /// Nil at the end of the queue, or if the queue was replaced while waiting.
    func advance() async -> CoreVideo? {
        let generation = queue.generation
        if queue.nextIndex < 0, queue.morePending { await loadPage() }
        guard generation == queue.generation else { return nil }
        var index = queue.nextIndex
        if index < 0, queue.morePending {
            // The page didn't come: carry on as if the queue ended here, and ask again later.
            queue.morePending = false
            index = queue.nextIndex
            queue.morePending = true
        }
        return index < 0 ? nil : move(to: Int(index))
    }

    /// Removes a video (never the current one). Call the result to put it back.
    func remove(at index: Int) -> (() -> Void)? {
        guard let removal = queue.removeAt(index: Int32(index)) else { return nil }
        publish()
        return { [weak self] in
            guard let self, self.queue.restore(removal: removal) else { return }
            self.publish()
        }
    }

    func move(from: Int, to: Int) {
        if queue.move(fromIndex: Int32(from), toIndex: Int32(to)) { publish() }
    }

    func setShuffled(_ shuffled: Bool) {
        if queue.setShuffled(enabled: shuffled) { publish() }
    }

    func setLooping(_ looping: Bool) {
        queue.setLooping(enabled: looping)
        publish()
    }

    /// Whether the queue moved to this video by itself, in which case it starts from the beginning.
    func isReachedByAdvance(_ id: String) -> Bool { queue.isReachedByAdvance(id: id) }

    func clear() {
        loading?.cancel()
        loading = nil
        token = nil
        loader = nil
        source = nil
        queue.clear()
        publish()
    }

    /// Gives a video another device handed over by id its title and channel.
    func name(_ id: String, title: String, channel: String) {
        guard var video = known[id] else { return }
        video.title = title
        video.channelName = channel
        known[id] = video
        publish()
    }

    // MARK: What Previous goes back to when there's no queue

    func recordOpened(_ video: CoreVideo) {
        remember([video])
        queue.recordOpened(id: video.id)
        canGoBackInHistory = queue.canGoBackInHistory
    }

    func previousInHistory() -> CoreVideo? {
        let id = queue.previousInHistory()
        canGoBackInHistory = queue.canGoBackInHistory
        return id.flatMap { known[$0] }
    }

    func clearHistory() {
        queue.clearHistory()
        canGoBackInHistory = false
    }

    // MARK: Private

    private func remember(_ list: [CoreVideo]) {
        for video in list { known[video.id] = video }
    }

    private func publish() {
        videos = queue.ids.compactMap { known[$0] }
        currentIndex = Int(queue.currentIndex)
        title = queue.title
        isLooping = queue.isLooping
        isShuffled = queue.isShuffled
        isVisible = queue.isVisible
        hasNext = queue.hasNext
        hasPrevious = queue.hasPrevious
        nextShownIndex = queue.nextShownIndex < 0 ? nil : Int(queue.nextShownIndex)
        if !queue.isEmpty, queue.remainingAfterCurrent <= Self.lookahead, queue.morePending {
            Task { await loadPage() }
        }
    }

    /// Loads one page at a time. A failed load keeps the token, so it is asked for again later.
    private func loadPage() async {
        if let loading { return await loading.value }
        guard let token, let loader else { return }
        let generation = queue.generation
        let task = Task {
            let page = try? await loader(token)
            guard !Task.isCancelled, generation == queue.generation else { return }
            loading = nil
            guard let page else { return }
            self.token = page.continuation
            queue.morePending = page.continuation != nil
            remember(page.videos)
            _ = queue.appendPage(generation: generation, ids: page.videos.map(\.id))
            publish()
        }
        loading = task
        await task.value
    }
}
