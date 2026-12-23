import Foundation

/// One subtitle track a video offers, in one language.
public struct CaptionTrack: Identifiable, Hashable, Sendable {
    public var languageCode: String
    public var name: String
    /// Where the track's text is fetched from, in the format Android asks for.
    public var baseURL: URL
    /// True for YouTube's automatic (speech-recognised) captions.
    public var isAutomatic: Bool

    /// True for YouTube's machine translation of another track.
    public var isTranslated = false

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

/// Reading and choosing caption tracks is Android's code (FlowCaptions in mac/SharedCore); this only
/// finds the lines showing at a moment.
public enum CaptionParser {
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
}
