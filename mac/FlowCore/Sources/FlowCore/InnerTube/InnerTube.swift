import Foundation

public enum InnerTubeError: Error, LocalizedError, Equatable {
    case http(status: Int)
    case unplayable(reason: String)
    case noPlayableStream

    public var errorDescription: String? {
        switch self {
        case .http(let status): "YouTube answered with HTTP \(status)."
        case .unplayable(let reason): reason
        case .noPlayableStream: "YouTube didn't offer a stream this Mac can play."
        }
    }
}

/// The RSS feed Subscriptions reads. Every request to YouTube's private API, the player
/// request included, goes through Flow's shared Kotlin core (mac/SharedCore).
public actor InnerTube {
    public static let shared = InnerTube()

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// The channel's newest uploads (up to 15) and its name, from its RSS feed.
    public func channelFeed(channelId: String) async throws -> (name: String, videos: [Video]) {
        var components = URLComponents(string: "https://www.youtube.com/feeds/videos.xml")!
        components.queryItems = [URLQueryItem(name: "channel_id", value: channelId)]
        let (data, response) = try await session.data(from: components.url!)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InnerTubeError.http(status: http.statusCode)
        }
        return ChannelFeedParser.parse(data, channelId: channelId)
    }
}
