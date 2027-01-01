import SwiftUI
import FlowCore

/// The search on screen. It lives in `AppState`, so it's still there when you come back.
@MainActor @Observable
final class SearchModel {
    /// The submitted query; empty before the first search.
    private(set) var query = ""
    private(set) var filter = QueryFilter()
    /// The query runs as typed, without YouTube's spelling correction.
    private(set) var exactQuery = false
    private(set) var items: [SearchItem] = []
    private(set) var correction: SearchSpelling?
    private(set) var musicFallback = false
    private(set) var continuation: String?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var nextPageFailed = false
    /// Shown when a pasted link can't be opened.
    var notice: String?

    /// `AppState` isn't tied to the main actor, so this can't be either.
    nonisolated init() {}

    @ObservationIgnored private var session: SearchSession?
    /// Counts searches, so an older one that answers late can't replace newer results.
    @ObservationIgnored private var number = 0

    /// The search came from the field on Shorts, so its filter isn't carried into the sidebar's.
    @ObservationIgnored private(set) var isFromShorts = false

    func submitShorts(_ text: String, filter: QueryFilter?, library: LibraryModel) {
        var shorts = QueryFilter()
        shorts.type = .shorts
        submit(text, filter: filter ?? shorts, library: library)
        isFromShorts = true
    }

    /// A search you asked for: kept in history with its filters.
    func submit(_ text: String, filter: QueryFilter? = nil, library: LibraryModel) {
        query = text
        if filter != nil { isFromShorts = false }
        self.filter = filter ?? self.filter
        exactQuery = false
        remember()
        library.didSearch(text)
        start(library)
    }

    func apply(_ new: QueryFilter, library: LibraryModel) {
        guard new != filter else { return }
        filter = new
        guard !query.isEmpty else { return }
        remember()
        start(library)
    }

    /// "Search instead for": the typed text exactly, keeping the filters.
    func searchExactly(_ text: String, library: LibraryModel) {
        query = text
        exactQuery = true
        start(library)
    }

    func retry(library: LibraryModel) {
        start(library)
    }

    private func start(_ library: LibraryModel) {
        number += 1
        let history = library.data.history
        let watched = history.filter { entry in
            entry.video.isShort == true
                ? entry.progress >= WatchRules.shortCompleteFraction
                : WatchRules.isWatched(fraction: entry.progress, duration: entry.video.duration)
        }
        session = SharedEngine.searchSession(
            query,
            filter: filter,
            exactQuery: exactQuery,
            blockedChannelIds: library.data.blockedChannels.map(\.id),
            watchedIds: watched.map(\.video.id)
        )
        items = []
        correction = nil
        musicFallback = false
        continuation = nil
        errorMessage = nil
        nextPageFailed = false
        isLoading = true
        Task { await load(number, token: nil) }
    }

    func loadMore() async {
        guard let continuation, !isLoading else { return }
        nextPageFailed = false
        await load(number, token: continuation)
    }

    private func load(_ search: Int, token: String?) async {
        guard let session, search == number else { return }
        do {
            let page = try await session.page(token)
            guard search == number else { return }
            items += page.items
            continuation = page.continuation
            musicFallback = page.musicFallback
            if token == nil { correction = page.correction }
        } catch {
            guard search == number else { return }
            if token == nil { errorMessage = error.localizedDescription } else { nextPageFailed = true }
        }
        isLoading = false
    }

    // MARK: History

    private func remember() {
        let defaults = UserDefaults.standard
        // Searches stay out of history during Deep Flow, as on Android.
        let keepsHistory = (defaults.object(forKey: "searchHistoryEnabled") as? Bool ?? true) && !DeepFlow.isActive
        Recap.searched(keepsHistory ? query : nil)
        guard keepsHistory else { return }
        let stored = SharedEngine.rememberingSearch(
            defaults.string(forKey: "searchHistory") ?? "",
            query: query,
            filter: filter,
            maxSize: defaults.object(forKey: "searchHistoryMaxSize") as? Int ?? 50
        )
        defaults.set(stored, forKey: "searchHistory")
    }
}
