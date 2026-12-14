import Foundation

/// Turns a WEB search response into `Video`s.
enum SearchParser {
    static func videos(from json: JSON) -> [Video] {
        json.all("videoRenderer").compactMap(video(from:))
    }

    static func video(from renderer: JSON) -> Video? {
        guard let id = renderer["videoId"]?.string,
              let title = renderer["title"]?.text else { return nil }
        let owner = renderer["ownerText"] ?? renderer["longBylineText"]
        return Video(
            id: id,
            title: title,
            channelName: owner?.text ?? "",
            channelId: owner?["runs"]?[0]?["navigationEndpoint"]?["browseEndpoint"]?["browseId"]?.string,
            duration: renderer["lengthText"]?.text.flatMap(parseDuration),
            viewCount: renderer["viewCountText"]?.text.flatMap(parseViewCount),
            thumbnailURL: bestThumbnail(renderer["thumbnail"])
        )
    }

    /// "1:02:03" -> 3723 seconds.
    static func parseDuration(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return TimeInterval(parts.reduce(0) { $0 * 60 + $1! })
    }

    /// "1,234,567 views" -> 1234567, "1.2M views" -> 1200000, "22K views" -> 22000.
    /// Related videos give just the number ("6.6K", "8.6M"), which is accepted too.
    /// Text that isn't a view count (such as "2 years ago" or "1h ago") returns nil.
    static func parseViewCount(_ text: String) -> Int? {
        let isBareCount = text.range(of: #"^[0-9][0-9.,]*[KkMmBb]?$"#, options: .regularExpression) != nil
        guard isBareCount || text.lowercased().contains("view") else { return nil }
        let numberChars = text.prefix { $0.isNumber || $0 == "," || $0 == "." || $0 == "\u{202F}" || $0 == "\u{00A0}" || $0 == " " }
        let rest = text.dropFirst(numberChars.count)
        let multipliers: [Character: Double] = ["K": 1_000, "M": 1_000_000, "B": 1_000_000_000]
        if let suffix = rest.first, let multiplier = multipliers[Character(suffix.uppercased())] {
            // Abbreviated: "." or "," is the decimal point.
            let number = numberChars.filter { $0.isNumber || $0 == "." || $0 == "," }
                .replacingOccurrences(of: ",", with: ".")
            return Double(number).map { Int(($0 * multiplier).rounded()) }
        }
        let digits = numberChars.filter(\.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }

    static func bestThumbnail(_ json: JSON?) -> URL? {
        let thumbnails = json?["thumbnails"]?.array ?? []
        let best = thumbnails.max { ($0["width"]?.int ?? 0) < ($1["width"]?.int ?? 0) }
        guard var string = best?["url"]?.string else { return nil }
        if string.hasPrefix("//") { string = "https:" + string }
        return URL(string: string)
    }
}
