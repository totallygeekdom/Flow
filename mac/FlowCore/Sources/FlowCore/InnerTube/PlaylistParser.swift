import Foundation

/// Reads a playlist page (WEB `browse` with browseId "VL" + playlist id).
enum PlaylistParser {
    static func parse(_ json: JSON, id: String) -> (playlist: Playlist, videos: [Video]) {
        let metadata = json["metadata"]?["playlistMetadataRenderer"]
        let header = json["header"]
        let title = metadata?["title"]?.string
            ?? header?.all("pageHeaderViewModel").first?["title"]?.all("content").first?.string
            ?? "Playlist"
        let owner = (header?.all("ownerText").first?.text
            ?? header?.all("avatarStackViewModel").first?.all("content").first?.string)
            .map(withoutByPrefix) ?? ""

        let videos = SearchParser.unique(
            json.all("playlistVideoRenderer").compactMap(video(from:))
                + json.all("lockupViewModel").compactMap(RelatedParser.lockupVideo(from:))
        )
        let playlist = Playlist(
            id: id,
            title: title,
            channelName: owner,
            videoCount: totalCount(in: header) ?? videos.count,
            thumbnailURL: videos.first?.thumbnailURL
        )
        return (playlist, videos)
    }

    static func video(from renderer: JSON) -> Video? {
        guard let id = renderer["videoId"]?.string, let title = renderer["title"]?.text,
              renderer["isPlayable"]?.bool != false else { return nil }
        let byline = renderer["shortBylineText"]
        return Video(
            id: id,
            title: title,
            channelName: byline?.text ?? "",
            channelId: byline?["runs"]?[0]?["navigationEndpoint"]?["browseEndpoint"]?["browseId"]?.string,
            duration: renderer["lengthSeconds"]?.int.map(TimeInterval.init)
                ?? renderer["lengthText"]?.text.flatMap(SearchParser.parseDuration),
            thumbnailURL: SearchParser.bestThumbnail(renderer["thumbnail"])
        )
    }

    /// The playlist's full length ("162 videos") from the header. The page
    /// itself only holds the first 100.
    static func totalCount(in header: JSON?) -> Int? {
        guard let header else { return nil }
        let texts = header.all("numVideosText").compactMap(\.text)
            + header.all("stats").flatMap(\.array).compactMap(\.text)
            + header.all("content").compactMap(\.string)
        return texts.lazy
            .filter { $0.range(of: #"^[0-9][0-9.,\x{202F}\x{00A0}]* videos?$"#, options: .regularExpression) != nil }
            .compactMap(SearchParser.leadingCount)
            .first
    }

    /// The new page header writes the owner as "by Name".
    static func withoutByPrefix(_ text: String) -> String {
        text.hasPrefix("by ") ? String(text.dropFirst(3)) : text
    }
}
