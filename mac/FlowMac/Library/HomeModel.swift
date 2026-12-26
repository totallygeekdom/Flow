import Foundation
import FlowCore

/// Home, as the views see it. The loading and mixing happen in the shared core (FlowHome);
/// this passes it your library, forwards what you do, and keeps the latest state.
@MainActor
@Observable
final class HomeModel {
    private(set) var snapshot = HomeSnapshot()
    private var queue: Task<Void, Never>?
    private var listener: Task<Void, Never>?
    /// The card each chip's list was left at. Not observed: scrolling shouldn't redraw Home.
    @ObservationIgnored var scrollPositions: [String: String] = [:]

    /// Home is on screen: hand over the library, then load (the first time) or resume paging.
    func show(data: LibraryData, feed: [Video]) {
        start()
        update(data: data, feed: feed)
        send("show") { try await SharedHome.show() }
    }

    func hide() { send("hide") { try await SharedHome.hide() } }

    /// Home pages on screen, one in each tab that shows Home.
    @ObservationIgnored private var pages: Set<UUID> = []

    func pageShown(_ page: UUID) { pages.insert(page) }

    func pageGone(_ page: UUID) {
        pages.remove(page)
        if pages.isEmpty { hide() }
    }

    /// The library or a Home setting changed.
    func update(data: LibraryData, feed: [Video]) {
        start()
        let preferences = HomePreferences.current
        send("update") { try await SharedHome.update(data, feed: feed, preferences: preferences) }
    }

    func refresh() { send("refresh") { try await SharedHome.refresh() } }
    func showNewVideos() { send("new videos") { try await SharedHome.showNewVideos() } }
    func retryLoadMore() { send("retry") { try await SharedHome.retryLoadMore() } }

    /// A card came on screen; load-more follows the furthest one.
    func cardAppeared(_ id: String) {
        guard let index = snapshot.cards.firstIndex(where: { $0.id == id }) else { return }
        send("viewport") { try await SharedHome.viewportChanged(index) }
    }

    func selectChip(_ key: String) { send("chip") { try await SharedHome.selectChip(key) } }
    func refreshChip() { send("chip refresh") { try await SharedHome.refreshChip() } }
    func chipCardShown(_ id: String) { send("chip card") { try await SharedHome.chipCardShown(id) } }

    func cardSeen(_ id: String) { send("impression") { try await SharedHome.cardsSeen([id]) } }
    func shortSeen(_ id: String) { send("impression") { try await SharedHome.shortsSeen([id]) } }
    func opened(_ id: String) { send("opened") { try await SharedHome.opened(id) } }

    func notInterested(_ video: Video) {
        let channelId = video.channelId ?? ""
        send("not interested") { try await SharedHome.notInterested(video.id, channelId: channelId) }
    }

    func markedWatched(_ id: String) { send("watched") { try await SharedHome.markedWatched(id) } }
    func restored(_ id: String) { send("restore") { try await SharedHome.restored(id) } }
    func dropChannel(_ id: String) { send("drop channel") { try await SharedHome.dropChannel(id) } }

    private func start() {
        guard listener == nil else { return }
        send("start") { try await SharedHome.start() }
        let started = queue
        listener = Task { [weak self] in
            await started?.value
            var version: Int64 = 0
            while !Task.isCancelled {
                do {
                    let next = try await SharedHome.nextState(after: version)
                    version = next.version
                    self?.snapshot = next
                } catch {
                    print("Home: \(error)")
                    return
                }
            }
        }
    }

    /// Runs calls into the shared core one after another, so an update lands before what follows it.
    private func send(_ what: String, _ work: @escaping @Sendable () async throws -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            do { try await work() } catch { print("Home \(what) failed: \(error)") }
        }
    }
}
