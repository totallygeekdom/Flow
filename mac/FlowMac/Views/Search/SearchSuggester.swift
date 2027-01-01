import AppKit
import SwiftUI
import FlowCore

/// What the list under the search field holds: your recent searches first (the newest eight until
/// you ask for all), then YouTube's suggestions, and which row the arrow keys are on.
@MainActor @Observable
final class SearchSuggester {
    enum Row: Identifiable {
        case recent(SearchHistoryEntry)
        case suggestion(SearchSuggestionRow)

        var id: String {
            switch self {
            case .recent(let entry): "recent \(entry.id)"
            case .suggestion(let suggestion): "suggestion \(suggestion.text)"
            }
        }
    }

    private(set) var typed = ""
    private(set) var recent: [SearchHistoryEntry] = []
    private(set) var remote: [SearchSuggestionRow] = []
    /// The row the arrow keys picked; nil means Return searches for what's typed.
    private(set) var selected: String?
    var showsAll = false { didSet { reload() } }

    @ObservationIgnored private var found: [SearchSuggestionRow] = []
    @ObservationIgnored private var fetch: Task<Void, Never>?

    var shownRecent: [SearchHistoryEntry] { showsAll ? recent : Array(recent.prefix(8)) }
    var rows: [Row] { shownRecent.map(Row.recent) + remote.map(Row.suggestion) }
    var selectedRow: Row? { rows.first { $0.id == selected } }

    func update(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        let changed = text != typed
        typed = text
        selected = nil
        let enabled = UserDefaults.standard.object(forKey: "searchSuggestionsEnabled") as? Bool ?? true
        if !enabled || text.count < 2 { found = [] }
        reload()
        fetch?.cancel()
        guard enabled, text.count >= 2, changed || found.isEmpty else { return }
        // Waits for a pause in typing, and drops the request for text you've since changed.
        fetch = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            let new = await SharedEngine.searchSuggestions(for: text)
            guard !Task.isCancelled, let new, let self else { return }
            found = new
            reload()
        }
    }

    /// Down is 1, up is -1. Going past either end comes back to the typed text.
    func move(_ step: Int) {
        let ids = rows.map(\.id)
        guard !ids.isEmpty else { return }
        guard let current = selected, let index = ids.firstIndex(of: current) else {
            selected = step > 0 ? ids.first : ids.last
            return
        }
        selected = ids.indices.contains(index + step) ? ids[index + step] : nil
    }

    func remove(_ entry: SearchHistoryEntry) {
        let defaults = UserDefaults.standard
        defaults.set(SharedEngine.removingSearch(defaults.string(forKey: "searchHistory") ?? "", id: entry.id),
                     forKey: "searchHistory")
        selected = nil
        reload()
    }

    func clearHistory() {
        UserDefaults.standard.set("", forKey: "searchHistory")
        Recap.searchHistoryCleared()
        selected = nil
        reload()
    }

    /// Asks first, then clears the history.
    func confirmClear() {
        let alert = NSAlert()
        alert.messageText = "Clear Search History?"
        alert.informativeText = "Permanently delete all search history."
        alert.addButton(withTitle: "Clear").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { clearHistory() }
    }

    private func reload() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "searchHistoryEnabled") as? Bool ?? true {
            recent = SharedEngine.searchHistory(
                defaults.string(forKey: "searchHistory") ?? "",
                typed: typed,
                autoDelete: defaults.bool(forKey: "searchHistoryAutoDelete"),
                retentionDays: defaults.object(forKey: "searchHistoryRetentionDays") as? Int ?? 90
            )
        } else {
            recent = []
        }
        // A query already listed from history isn't offered twice.
        let listed = Set(shownRecent.map { Self.normalized($0.query) })
        remote = found.filter { !listed.contains(Self.normalized($0.text)) }
    }

    private static func normalized(_ query: String) -> String {
        query.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
