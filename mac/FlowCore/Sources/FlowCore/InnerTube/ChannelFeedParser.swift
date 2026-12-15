import Foundation

/// Reads a channel's RSS feed (youtube.com/feeds/videos.xml?channel_id=...).
///
/// The feed lists the channel's 15 newest uploads with their dates. It's a
/// stable public URL, which is why the Android app builds its subscription
/// feed from it too (`data/subscriptions/ChannelRssClient.kt`).
final class ChannelFeedParser: NSObject, XMLParserDelegate {
    private(set) var channelName = ""
    private(set) var videos: [Video] = []

    private var current: [String: String] = [:]
    private var thumbnail: URL?
    private var views: Int?
    private var text = ""
    private var inEntry = false

    private static let dateFormatter = ISO8601DateFormatter()

    static func parse(_ data: Data, channelId: String) -> (name: String, videos: [Video]) {
        let delegate = ChannelFeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        let videos = delegate.videos.map { video -> Video in
            var video = video
            video.channelId = video.channelId ?? channelId
            return video
        }
        return (delegate.channelName, videos)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        switch name {
        case "entry":
            inEntry = true
            current = [:]
            thumbnail = nil
            views = nil
        case "media:thumbnail":
            thumbnail = attributes["url"].flatMap(URL.init(string:))
        case "media:statistics":
            views = attributes["views"].flatMap(Int.init)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if inEntry {
            switch name {
            case "yt:videoId", "title", "yt:channelId", "published":
                current[name] = value
            case "name":
                current["author"] = value
            case "entry":
                inEntry = false
                if let id = current["yt:videoId"], let title = current["title"] {
                    videos.append(Video(
                        id: id,
                        title: title,
                        channelName: current["author"] ?? channelName,
                        channelId: current["yt:channelId"],
                        viewCount: views,
                        thumbnailURL: thumbnail,
                        publishedAt: current["published"].flatMap(Self.dateFormatter.date(from:))
                    ))
                }
            default:
                break
            }
        } else if name == "title", channelName.isEmpty {
            channelName = value
        }
    }
}
