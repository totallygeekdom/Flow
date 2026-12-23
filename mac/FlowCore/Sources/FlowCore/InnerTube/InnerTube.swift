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

/// What's left of the Mac's own client for YouTube's private "InnerTube" API: stream
/// URLs for playback and downloads, and the RSS feed Subscriptions reads. Everything
/// else goes through Flow's shared Kotlin core (mac/SharedCore).
///
/// It's an `actor`, so its mutable state (the visitor id) is only ever touched
/// by one task at a time. Callers just `await` its methods.
public actor InnerTube {
    public static let shared = InnerTube()

    private static let baseURL = URL(string: "https://www.youtube.com/youtubei/v1/")!

    private let session: URLSession
    private let gl: String
    private let hl: String
    /// An anonymous visitor id YouTube hands out. Requests that carry one look
    /// like a returning browser and are less likely to be refused.
    private var visitorData: String?

    public init(session: URLSession = .shared, locale: Locale = .current) {
        self.session = session
        self.gl = locale.region?.identifier ?? "US"
        self.hl = locale.language.languageCode?.identifier ?? "en"
    }

    // MARK: Endpoints

    /// Fetches everything needed to play a video: details and stream URLs.
    public func player(videoId: String) async throws -> PlayerInfo {
        if visitorData == nil { try? await mintVisitorData() }
        let body: [String: Any] = ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true]
        let json = try await post("player", client: .visionOS, body: body)
        do {
            return try PlayerParser.info(from: json)
        } catch InnerTubeError.unplayable where json["playabilityStatus"]?["status"]?.string == "LOGIN_REQUIRED" {
            // "Sign in to confirm you're not a bot": the visitor id we hold (often one a search
            // response replaced ours with) was refused. A freshly minted one is accepted, so try once more.
            visitorData = nil
            try? await mintVisitorData()
            let retry = try await post("player", client: .visionOS, body: body)
            return try PlayerParser.info(from: retry)
        }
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

    // MARK: Plumbing

    /// Forgets the anonymous visitor id, so the next request starts a fresh one. For when
    /// YouTube starts refusing the URLs it handed out.
    public func resetVisitor() {
        visitorData = nil
    }

    private func mintVisitorData() async throws {
        _ = try await post("visitor_id", client: .web, body: [:])
    }

    private func post(_ endpoint: String, client: ClientProfile, body: [String: Any]) async throws -> JSON {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        request.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "X-Origin")
        request.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        if let visitorData { request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }

        var payload = body
        payload["context"] = client.context(gl: gl, hl: hl, visitorData: visitorData)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InnerTubeError.http(status: http.statusCode)
        }
        let json = try JSON(data: data)
        if let fresh = json["responseContext"]?["visitorData"]?.string, !fresh.isEmpty {
            visitorData = fresh
        }
        return json
    }
}
