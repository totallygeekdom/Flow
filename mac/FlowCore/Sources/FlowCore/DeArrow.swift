import Foundation

/// DeArrow (https://dearrow.ajay.app) replaces clickbait titles and thumbnails with
/// community-made ones. This mirrors Android Flow's DeArrowBrandingPolicy.
public struct DeArrowBranding: Equatable, Sendable {
    public var title: String?
    public var thumbnailURL: URL?
    public init(title: String? = nil, thumbnailURL: URL? = nil) {
        self.title = title
        self.thumbnailURL = thumbnailURL
    }
}

public enum DeArrow {
    struct Response: Decodable {
        struct Title: Decodable { var title: String; var original: Bool; var votes: Int; var locked: Bool }
        struct Thumbnail: Decodable { var timestamp: Double?; var original: Bool; var votes: Int; var locked: Bool }
        var titles: [Title] = []
        var thumbnails: [Thumbnail] = []
    }

    /// Picks the first title and thumbnail the community hasn't voted down (or that a
    /// moderator locked), skipping the ones that just restate the original.
    static func resolve(_ response: Response, videoId: String) -> DeArrowBranding? {
        let title = response.titles
            .first { $0.locked || $0.votes >= 0 }
            .flatMap { $0.original ? nil : stripCaseMarkers($0.title) }
            .flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        var thumbnail: URL?
        if let pick = response.thumbnails.first(where: { $0.locked || $0.votes >= 0 }),
           !pick.original, let time = pick.timestamp {
            var parts = URLComponents(string: "https://dearrow-thumb.ajay.app/api/v1/getThumbnail")!
            parts.queryItems = [URLQueryItem(name: "videoID", value: videoId), URLQueryItem(name: "time", value: String(time))]
            thumbnail = parts.url
        }
        return title == nil && thumbnail == nil ? nil : DeArrowBranding(title: title, thumbnailURL: thumbnail)
    }

    /// DeArrow marks a word to keep its capitals with a leading ">"; that isn't part of the title.
    static func stripCaseMarkers(_ title: String) -> String {
        var out = ""
        var atWordStart = true
        let chars = Array(title)
        for (i, c) in chars.enumerated() {
            let isMarker = c == ">" && atWordStart && i + 1 < chars.count && !chars[i + 1].isWhitespace
            if !isMarker { out.append(c) }
            atWordStart = c.isWhitespace
        }
        return out
    }

    /// The picture a card shows. With `thumbnailsOnly` the uploader's own is never asked for, as on
    /// Android: the card waits for DeArrow's answer, then shows its frame or YouTube's automatic one.
    /// Shorts, and videos without a length (live and upcoming), keep their own picture.
    public static func cardThumbnail(for video: Video, branding: DeArrowBranding?, answered: Bool,
                                     enabled: Bool, thumbnailsOnly: Bool) -> URL? {
        guard enabled else { return video.thumbnailURL }
        guard thumbnailsOnly, !video.isShort, video.duration != nil else {
            return branding?.thumbnailURL ?? video.thumbnailURL
        }
        guard answered else { return nil }
        return branding?.thumbnailURL ?? URL(string: "https://i.ytimg.com/vi/\(video.id)/hq2.jpg")
    }

    public static func branding(for videoId: String) async -> DeArrowBranding? {
        await cache.branding(for: videoId)
    }

    private static let cache = Cache()

    private actor Cache {
        private var known: [String: DeArrowBranding?] = [:]

        func branding(for videoId: String) async -> DeArrowBranding? {
            if let hit = known[videoId] { return hit }
            guard var parts = URLComponents(string: "https://sponsor.ajay.app/api/branding") else { return nil }
            parts.queryItems = [URLQueryItem(name: "videoID", value: videoId)]
            guard let url = parts.url,
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
            // 404 means DeArrow has nothing for this video: remember that. Other failures aren't cached.
            if status == 404 { known[videoId] = .some(nil); return nil }
            guard status == 200, let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
            let result = resolve(decoded, videoId: videoId)
            known[videoId] = .some(result)
            return result
        }
    }
}
