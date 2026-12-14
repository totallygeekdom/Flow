import Foundation

/// Turns a video's title (and description, when known) into a `ContentVector`.
///
/// A simplified NeuroTokenizer.kt: words and two-word phrases, weighted by how
/// rare they are among videos you've watched (IDF), so "minecraft" counts for
/// more than "video". Duration, pacing and complexity use the same formulas.
public enum NeuroTokenizer {
    static let titleWordWeight = 1.0
    static let phraseWeight = 1.5
    static let descriptionWeight = 0.3

    static let stopWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "for", "from", "get", "got",
        "has", "have", "how", "i", "if", "in", "into", "is", "it", "its", "just", "me", "my", "no", "not",
        "of", "on", "or", "our", "out", "so", "than", "that", "the", "their", "them", "then", "there",
        "these", "they", "this", "to", "too", "up", "us", "was", "we", "were", "what", "when", "where",
        "which", "who", "why", "will", "with", "you", "your", "all", "about", "after", "again", "more",
        "most", "some", "very", "vs", "ft", "feat", "official", "video", "videos", "new", "full", "hd", "4k",
        "1080p", "part", "episode", "ep", "pt", "watch", "best", "first", "one", "here", "now", "every",
        "ever", "never", "really", "made", "make", "making", "day", "days", "time", "youtube", "channel",
        "subscribe", "shorts", "short", "live", "stream", "w", "s", "t", "http", "https", "www", "com",
        "include", "includes", "including", "intro", "outro", "chapter", "chapters", "timestamp", "timestamps",
        "link", "links", "follow", "patreon", "discord", "twitter", "instagram", "tiktok", "merch",
    ]

    static let highPacingWords = ["compilation", "tiktok", "highlights", "speedrun", "trailer", "shorts",
                                  "montage", "moments", "best of", "try not to", "funny", "fails", "reaction"]
    static let lowPacingWords = ["podcast", "essay", "ambient", "explained", "study", "meditation", "sleep",
                                 "asmr", "relaxing", "calm", "deep dive", "documentary", "lecture", "interview"]

    /// Splits text into lowercase words, dropping punctuation and stop words.
    public static func tokenize(_ text: String) -> [String] {
        // Links in descriptions would otherwise add "https", "www" and "com".
        let lowered = text.lowercased()
            .replacing(#/(https?://|www\.)\S+/#, with: " ")
        var words: [String] = []
        var current = ""
        for character in lowered {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty { words.append(current) }
        // Bare numbers ("10", "2024") say little about a topic.
        return words.map(stem).filter { $0.count > 1 && !stopWords.contains($0) && !$0.allSatisfy(\.isNumber) }
    }

    /// A very light plural stem: "games" -> "game", but not "boss" or "news".
    static func stem(_ word: String) -> String {
        guard word.count > 4, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"),
              !word.hasSuffix("is"), word != "news" else { return word }
        return String(word.dropLast())
    }

    /// The topic keys of a text: its words plus adjacent word pairs.
    public static func keys(_ text: String) -> (words: [String], phrases: [String]) {
        let words = tokenize(text)
        let phrases = zip(words, words.dropFirst()).map { "\($0) \($1)" }
        return (words, phrases)
    }

    /// Builds the vector for `video`. `documentFrequency` and `totalDocuments`
    /// come from the brain and make common words count for less.
    public static func vector(for video: Video, description: String? = nil,
                              documentFrequency: [String: Int] = [:], totalDocuments: Int = 0) -> ContentVector {
        func idf(_ key: String) -> Double {
            guard totalDocuments > 0 else { return 1 }
            let frequency = Double(documentFrequency[key] ?? 0)
            return min(log((Double(totalDocuments) + 1) / (frequency + 1)) + 1, 4)
        }

        var topics: [String: Double] = [:]
        let title = keys(video.title)
        for word in title.words { topics[word, default: 0] += titleWordWeight * idf(word) }
        for phrase in title.phrases { topics[phrase, default: 0] += phraseWeight * idf(phrase) }

        if let description, !description.isEmpty {
            let firstLines = description.split(separator: "\n").prefix(3).joined(separator: " ")
            for word in Set(tokenize(firstLines)) where topics[word] == nil {
                topics[word] = descriptionWeight * idf(word)
            }
        }

        let magnitude = topics.values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        if magnitude > 0 { topics = topics.mapValues { $0 / magnitude } }

        let seconds = video.duration ?? 300
        let duration = min(max(log(1 + seconds) / log(1 + 7200), 0), 1)

        let lowerTitle = video.title.lowercased()
        let high = highPacingWords.filter(lowerTitle.contains).count
        let low = lowPacingWords.filter(lowerTitle.contains).count
        let pacing: Double = high > low ? min(0.6 + Double(high) * 0.1, 0.95)
            : low > high ? max(0.4 - Double(low) * 0.1, 0.05) : 0.5

        let rawWords = video.title.split(whereSeparator: \.isWhitespace).filter { $0.count > 1 }
        let averageWordLength = rawWords.isEmpty ? 4 : Double(rawWords.map(\.count).reduce(0, +)) / Double(rawWords.count)
        let chapters = (description ?? "").matches(of: #/\d{1,2}:\d{2}/#).count >= 3
        let complexity = min(
            min(Double(video.title.count) / 80, 0.4) + min(averageWordLength / 8, 0.4) + (chapters ? 0.2 : 0),
            1
        )

        return ContentVector(topics: topics, duration: duration, pacing: pacing, complexity: complexity)
    }
}
