import Foundation

/// Reads the "up next" videos beside a video page (the `next` endpoint).
///
/// YouTube currently sends these as `lockupViewModel`s; older responses used
/// `compactVideoRenderer`. We accept both.
enum RelatedParser {
    static func videos(from json: JSON) -> [Video] {
        let compact = json.all("compactVideoRenderer").compactMap(compactVideo(from:))
        let lockups = json.all("lockupViewModel").compactMap(lockupVideo(from:))
        var seen = Set<String>()
        return (compact + lockups).filter { seen.insert($0.id).inserted }
    }

    static func compactVideo(from renderer: JSON) -> Video? {
        guard let id = renderer["videoId"]?.string, let title = renderer["title"]?.text else { return nil }
        let byline = renderer["longBylineText"] ?? renderer["shortBylineText"]
        return Video(
            id: id,
            title: title,
            channelName: byline?.text ?? "",
            channelId: byline?["runs"]?[0]?["navigationEndpoint"]?["browseEndpoint"]?["browseId"]?.string,
            duration: renderer["lengthText"]?.text.flatMap(SearchParser.parseDuration),
            viewCount: renderer["viewCountText"]?.text.flatMap(SearchParser.parseViewCount),
            thumbnailURL: SearchParser.bestThumbnail(renderer["thumbnail"])
        )
    }

    static func lockupVideo(from lockup: JSON) -> Video? {
        guard lockup["contentType"]?.string == "LOCKUP_CONTENT_TYPE_VIDEO",
              let id = lockup["contentId"]?.string,
              let metadata = lockup["metadata"]?["lockupMetadataViewModel"],
              let title = metadata["title"]?["content"]?.string else { return nil }

        let rows = metadata["metadata"]?["contentMetadataViewModel"]?["metadataRows"]?.array ?? []
        let parts = rows.flatMap { $0["metadataParts"]?.array ?? [] }.compactMap { $0["text"]?["content"]?.string }
        // Rows mix the channel name, views and age in no fixed order; a channel's
        // own tab leaves the name out. Sort each part by what it looks like.
        let viewCount = parts.lazy.compactMap(SearchParser.parseViewCount).first
        let publishedText = parts.first(where: isAgeText)
        let channelName = parts.first { SearchParser.parseViewCount($0) == nil && !isAgeText($0) } ?? ""

        let badge = lockup.all("thumbnailBadgeViewModel").first?["text"]?.string
        let sources = lockup["contentImage"]?["thumbnailViewModel"]?["image"]?["sources"]?.array ?? []
        let thumbnail = sources.max { ($0["width"]?.int ?? 0) < ($1["width"]?.int ?? 0) }?["url"]?.string

        let channelId = lockup.all("browseEndpoint").first?["browseId"]?.string

        return Video(
            id: id,
            title: title,
            channelName: channelName,
            channelId: channelId?.hasPrefix("UC") == true ? channelId : nil,
            duration: badge.flatMap(SearchParser.parseDuration),
            viewCount: viewCount,
            thumbnailURL: thumbnail.flatMap(URL.init(string:)),
            publishedText: publishedText
        )
    }

    /// "3 days ago", "Streamed 2 weeks ago", "Premiered 1 year ago".
    static func isAgeText(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasSuffix(" ago") || lower.hasPrefix("streamed") || lower.hasPrefix("premiered")
            || lower.hasPrefix("scheduled")
    }
}
