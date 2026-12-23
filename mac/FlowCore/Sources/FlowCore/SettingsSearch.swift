import Foundation

/// Ranks settings against what you type in Settings, the way Android's `SettingsSearch` does.
///
/// Every word has to match somewhere. A match in the title outranks one in a keyword, which
/// outranks the description, which outranks the page's name.
public enum SettingsSearch {
    public struct Entry: Hashable, Sendable {
        public let page: String
        public let pageTitle: String
        public let title: String
        public let summary: String?
        public let keywords: [String]

        public init(page: String, pageTitle: String, title: String, summary: String? = nil, keywords: [String] = []) {
            self.page = page
            self.pageTitle = pageTitle
            self.title = title
            self.summary = summary
            self.keywords = keywords
        }
    }

    /// Best match first; equal matches keep the order the pages show them in.
    public static func search(_ query: String, in entries: [Entry]) -> [Entry] {
        let words = split(fold(query))
        guard !words.isEmpty else { return [] }
        let scored: [(index: Int, score: Int, entry: Entry)] = entries.enumerated().compactMap { index, entry in
            var total = 0
            for word in words {
                guard let score = score(word, entry) else { return nil }
                total += score
            }
            return (index, total, entry)
        }
        return scored.sorted { ($1.score, $0.index) < ($0.score, $1.index) }.map(\.entry)
    }

    private static func score(_ word: String, _ entry: Entry) -> Int? {
        let title = fold(entry.title)
        if title.hasPrefix(word) { return 100 }
        if split(title).contains(where: { $0.hasPrefix(word) }) { return 80 }
        if title.contains(word) { return 60 }
        let keywords = entry.keywords.map(fold)
        if keywords.contains(where: { $0.hasPrefix(word) }) { return 55 }
        if keywords.contains(where: { $0.contains(word) }) { return 40 }
        if let summary = entry.summary, fold(summary).contains(word) { return 25 }
        if fold(entry.pageTitle).contains(word) { return 15 }
        return nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func split(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
