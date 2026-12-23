import Foundation

/// One subtitle track a video offers, in one language.
public struct CaptionTrack: Identifiable, Hashable, Sendable {
    public var languageCode: String
    public var name: String
    /// Where the track's text is fetched from (add `fmt=json3` for timed JSON).
    public var baseURL: URL
    /// True for YouTube's automatic (speech-recognised) captions.
    public var isAutomatic: Bool

    public var id: String { languageCode + (isAutomatic ? "-auto" : "") }

    public init(languageCode: String, name: String, baseURL: URL, isAutomatic: Bool = false) {
        self.languageCode = languageCode
        self.name = name
        self.baseURL = baseURL
        self.isAutomatic = isAutomatic
    }

    /// The URL that returns this track as timed JSON.
    public var jsonURL: URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        var items = (components?.queryItems ?? []).filter { $0.name != "fmt" }
        items.append(URLQueryItem(name: "fmt", value: "json3"))
        components?.queryItems = items
        return components?.url ?? baseURL
    }
}

/// A line of subtitle text shown from `start` to `end`, in seconds.
public struct CaptionCue: Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public enum CaptionParser {
    /// The tracks listed in a player response's `captions` block.
    static func tracks(from json: JSON) -> [CaptionTrack] {
        let list = json["captions"]?["playerCaptionsTracklistRenderer"]?["captionTracks"]?.array ?? []
        return list.compactMap { track in
            guard let code = track["languageCode"]?.string,
                  let urlString = track["baseUrl"]?.string,
                  let url = URL(string: urlString) else { return nil }
            let name = track["name"]?["simpleText"]?.string
                ?? track["name"]?["runs"]?[0]?["text"]?.string
                ?? code
            return CaptionTrack(languageCode: code, name: name, baseURL: url, isAutomatic: track["kind"]?.string == "asr")
        }
    }

    /// Cues from a `fmt=json3` response, in time order. Events with no text (window setup) are dropped.
    public static func cues(from data: Data) -> [CaptionCue] {
        guard let json = try? JSON(data: data) else { return [] }
        var cues: [CaptionCue] = []
        for event in json["events"]?.array ?? [] {
            guard let startMs = event["tStartMs"]?.int else { continue }
            let text = (event["segs"]?.array ?? [])
                .compactMap { $0["utf8"]?.string }
                .joined()
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let durationMs = event["dDurationMs"]?.int ?? 2_000
            cues.append(CaptionCue(start: Double(startMs) / 1000, end: Double(startMs + durationMs) / 1000, text: text))
        }
        cues.sort { $0.start < $1.start }
        // Automatic captions roll: each line starts before the last one ends. Cut each short so
        // one line is replaced by the next instead of overlapping it.
        for index in cues.indices.dropLast() where cues[index].end > cues[index + 1].start {
            cues[index].end = cues[index + 1].start
        }
        return cues
    }

    /// Tracks in the order a menu should list them: your language, then English, then the rest,
    /// with human-made before automatic.
    public static func ordered(_ tracks: [CaptionTrack], preferredLanguage: String) -> [CaptionTrack] {
        func rank(_ track: CaptionTrack) -> Int {
            let code = track.languageCode
            let base = code.split(separator: "-").first.map(String.init) ?? code
            if base == preferredLanguage { return 0 }
            if base == "en" { return 1 }
            return 2
        }
        return tracks.enumerated().sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            if a.isAutomatic != b.isAutomatic { return !a.isAutomatic }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The cue to show at `time`, if any. `cues` must be sorted by start.
    public static func cue(in cues: [CaptionCue], at time: Double) -> CaptionCue? {
        var low = 0
        var high = cues.count
        // The last cue that starts at or before `time`.
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        // Cues can overlap (auto captions), so look back a few for one still showing.
        for index in stride(from: low - 1, through: max(low - 4, 0), by: -1) where cues[index].end > time {
            return cues[index]
        }
        return nil
    }
}
