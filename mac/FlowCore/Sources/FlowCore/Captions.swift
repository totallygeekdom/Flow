import Foundation

/// One subtitle track a video offers, in one language.
public struct CaptionTrack: Identifiable, Hashable, Sendable {
    public var languageCode: String
    public var name: String
    /// Where the track's text is fetched from (add `fmt=json3` for timed JSON).
    public var baseURL: URL
    /// True for YouTube's automatic (speech-recognised) captions.
    public var isAutomatic: Bool

    /// True for YouTube's machine translation of another track.
    public var isTranslated = false
    /// Whether YouTube can translate this track into other languages.
    public var isTranslatable = false

    public var id: String { languageCode + (isTranslated ? "-translated" : isAutomatic ? "-auto" : "") }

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
            var result = CaptionTrack(languageCode: code, name: name, baseURL: url, isAutomatic: track["kind"]?.string == "asr")
            result.isTranslatable = track["isTranslatable"]?.bool ?? false
            return result
        }
    }

    /// The languages YouTube offers to translate this video's captions into.
    static func translationLanguages(from json: JSON) -> [String] {
        let list = json["captions"]?["playerCaptionsTracklistRenderer"]?["translationLanguages"]?.array ?? []
        return list.compactMap { $0["languageCode"]?.string }
    }

    /// A machine translation into `language`, for a video with no track in it, as Android Flow adds
    /// one. Nil when there's no preference, the video already has the language, or YouTube can't.
    public static func translation(of tracks: [CaptionTrack], offered: [String], into language: String) -> CaptionTrack? {
        guard hasPreference(language),
              let code = offered.first(where: { baseLanguage($0) == baseLanguage(language) }),
              bestMatch(in: tracks, language: code) == nil else { return nil }
        // Translate the speech track first, then a human one.
        let translatable = tracks.filter(\.isTranslatable)
        guard let source = translatable.first(where: \.isAutomatic) ?? translatable.first,
              var components = URLComponents(url: source.baseURL, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = (components.queryItems ?? []).filter { $0.name != "tlang" }
            + [URLQueryItem(name: "tlang", value: code)]
        guard let url = components.url else { return nil }
        let name = Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
        var track = CaptionTrack(languageCode: code, name: "\(name) (translated)", baseURL: url, isAutomatic: true)
        track.isTranslated = true
        return track
    }

    /// "none" is Android's stored value for no preferred language.
    private static func hasPreference(_ language: String) -> Bool { !language.isEmpty && language != "none" }

    private static func baseLanguage(_ tag: String) -> String {
        String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()
    }

    /// The track in `language`: the exact tag before a regional one, human-made before automatic.
    public static func bestMatch(in tracks: [CaptionTrack], language: String) -> CaptionTrack? {
        guard hasPreference(language) else { return nil }
        func rank(_ track: CaptionTrack) -> Int {
            (track.languageCode.lowercased() == language.lowercased() ? 0 : 2) + (track.isAutomatic ? 1 : 0)
        }
        return tracks.filter { baseLanguage($0.languageCode) == baseLanguage(language) }.min { rank($0) < rank($1) }
    }

    /// The track captions open on when they turn on by themselves: the preferred language, else a
    /// human-made track, else the first one.
    public static func automaticChoice(_ tracks: [CaptionTrack], language: String) -> CaptionTrack? {
        bestMatch(in: tracks, language: language) ?? tracks.first { !$0.isAutomatic } ?? tracks.first
    }

    /// Cues from a `fmt=json3` response, in time order. Events with no text (window setup) are dropped.
    /// An automatic track is shown one line at a time; a human-made one keeps its own line breaks
    /// and lets lines overlap.
    public static func cues(from data: Data, automatic: Bool = true) -> [CaptionCue] {
        guard let json = try? JSON(data: data) else { return [] }
        var cues: [CaptionCue] = []
        for event in json["events"]?.array ?? [] {
            guard let startMs = event["tStartMs"]?.int else { continue }
            let text = (event["segs"]?.array ?? [])
                .compactMap { $0["utf8"]?.string }
                .joined()
                .replacingOccurrences(of: "\n", with: automatic ? " " : "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let durationMs = event["dDurationMs"]?.int ?? 2_000
            cues.append(CaptionCue(start: Double(startMs) / 1000, end: Double(startMs + durationMs) / 1000, text: text))
        }
        cues.sort { $0.start < $1.start }
        // Automatic captions roll: each line starts before the last one ends. Cut each short so
        // one line is replaced by the next instead of overlapping it.
        for index in cues.indices.dropLast() where automatic && cues[index].end > cues[index + 1].start {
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

    /// Everything on screen at `time`: overlapping lines stack, the earlier one on top.
    public static func text(in cues: [CaptionCue], at time: Double) -> String? {
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let lines = cues[max(low - 4, 0)..<low].filter { $0.end > time }.map(\.text)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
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
