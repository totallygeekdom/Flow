import Foundation

/// Turns a WEB search response into `Video`s.
enum SearchParser {
    static func videos(from json: JSON) -> [Video] {
        let shortIds = Set(shorts(from: json).map(\.id))
        return json.all("videoRenderer").compactMap(video(from:)).filter { !shortIds.contains($0.id) }
    }

    static func results(from json: JSON) -> SearchResults {
        SearchResults(
            channels: unique(json.all("channelRenderer").compactMap(channel(from:))),
            shorts: shorts(from: json),
            playlists: unique(json.all("playlistRenderer").compactMap(playlist(from:))
                + json.all("lockupViewModel").compactMap(lockupPlaylist(from:)))
                .filter { !isMix($0.id) },
            videos: videos(from: json)
        )
    }

    static func unique<T: Identifiable>(_ items: [T]) -> [T] {
        var seen = Set<T.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }

    // MARK: Channels

    static func channel(from renderer: JSON) -> Channel? {
        guard let id = renderer["channelId"]?.string, let name = renderer["title"]?.text else { return nil }
        // YouTube puts the @handle in subscriberCountText and the subscriber count in
        // videoCountText for channels that have a handle.
        let texts = [renderer["subscriberCountText"]?.text, renderer["videoCountText"]?.text].compactMap { $0 }
        return Channel(
            id: id,
            name: name,
            thumbnailURL: bestThumbnail(renderer["thumbnail"]),
            subscriberText: texts.first { $0.localizedCaseInsensitiveContains("subscriber") }
        )
    }

    // MARK: Playlists

    static func playlist(from renderer: JSON) -> Playlist? {
        guard let id = renderer["playlistId"]?.string, let title = renderer["title"]?.text else { return nil }
        let thumbnail = bestThumbnail(renderer["thumbnail"])
            ?? bestThumbnail(renderer["thumbnails"]?[0])
            ?? bestThumbnail(renderer["thumbnailRenderer"]?["playlistVideoThumbnailRenderer"]?["thumbnail"])
        return Playlist(
            id: id,
            title: title,
            channelName: (renderer["shortBylineText"] ?? renderer["longBylineText"])?.text ?? "",
            videoCount: renderer["videoCount"]?.int ?? renderer["videoCountText"]?.text.flatMap(leadingCount),
            thumbnailURL: thumbnail
        )
    }

    static func lockupPlaylist(from lockup: JSON) -> Playlist? {
        guard lockup["contentType"]?.string == "LOCKUP_CONTENT_TYPE_PLAYLIST",
              let id = lockup["contentId"]?.string,
              let metadata = lockup["metadata"]?["lockupMetadataViewModel"],
              let title = metadata["title"]?["content"]?.string else { return nil }
        let parts = (metadata["metadata"]?["contentMetadataViewModel"]?["metadataRows"]?.array ?? [])
            .flatMap { $0["metadataParts"]?.array ?? [] }
            .compactMap { $0["text"]?["content"]?.string }
        let badges = lockup.all("thumbnailBadgeViewModel").compactMap { $0["text"]?.string }
        return Playlist(
            id: id,
            title: title,
            channelName: parts.first ?? "",
            videoCount: badges.lazy.compactMap(leadingCount).first,
            thumbnailURL: largestSource(lockup.all("sources").first)
        )
    }

    /// Mixes ("RD…") are endless radio queues made for each viewer; they have
    /// no playlist page, so opening one would show nothing.
    static func isMix(_ playlistId: String) -> Bool {
        playlistId.hasPrefix("RD")
    }

    /// "1,234 videos" -> 1234.
    static func leadingCount(_ text: String) -> Int? {
        let digits = text.prefix { $0.isNumber || $0 == "," || $0 == "." }.filter(\.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }

    // MARK: Shorts

    static func shorts(from json: JSON) -> [Video] {
        unique(json.all("shortsLockupViewModel").compactMap(shortsLockup(from:))
            + json.all("reelItemRenderer").compactMap(reelItem(from:)))
    }

    static func shortsLockup(from lockup: JSON) -> Video? {
        let watch = lockup["onTap"]?["innertubeCommand"]?["reelWatchEndpoint"]
        let id = watch?["videoId"]?.string
            ?? lockup["entityId"]?.string.map { $0.replacingOccurrences(of: "shorts-shelf-item-", with: "") }
        guard let id, !id.isEmpty else { return nil }
        let overlay = lockup["overlayMetadata"]
        return Video(
            id: id,
            title: overlay?["primaryText"]?["content"]?.string ?? "",
            channelName: "",
            viewCount: overlay?["secondaryText"]?["content"]?.string.flatMap(parseViewCount),
            thumbnailURL: largestSource(lockup.all("sources").first) ?? bestThumbnail(watch?["thumbnail"]),
            isShort: true
        )
    }

    static func reelItem(from renderer: JSON) -> Video? {
        guard let id = renderer["videoId"]?.string else { return nil }
        return Video(
            id: id,
            title: renderer["headline"]?.text ?? "",
            channelName: "",
            viewCount: renderer["viewCountText"]?.text.flatMap(parseViewCount),
            thumbnailURL: bestThumbnail(renderer["thumbnail"]),
            isShort: true
        )
    }

    static func largestSource(_ sources: JSON?) -> URL? {
        let best = sources?.array.max { ($0["width"]?.int ?? 0) < ($1["width"]?.int ?? 0) }
        guard var string = best?["url"]?.string else { return nil }
        if string.hasPrefix("//") { string = "https:" + string }
        return URL(string: string)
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
            thumbnailURL: bestThumbnail(renderer["thumbnail"]),
            publishedText: renderer["publishedTimeText"]?.text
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
