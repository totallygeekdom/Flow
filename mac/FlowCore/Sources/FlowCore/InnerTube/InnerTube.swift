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

/// A small client for YouTube's private "InnerTube" API, the same one the
/// official apps and the Android version of Flow use.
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

    /// Searches YouTube for videos.
    public func search(_ query: String) async throws -> [Video] {
        let json = try await post("search", client: .web, body: ["query": query])
        return SearchParser.videos(from: json)
    }

    /// Searches YouTube and returns channels, Shorts, playlists and videos.
    public func searchAll(_ query: String) async throws -> SearchResults {
        // A plain search seldom includes real playlists, only auto-made mixes,
        // so ask for playlists separately at the same time.
        async let playlists = try? searchPlaylists(query)
        let json = try await post("search", client: .web, body: ["query": query])
        var results = SearchParser.results(from: json)
        results.playlists = SearchParser.unique((await playlists ?? []) + results.playlists)
        results.continuation = ContinuationParser.token(in: json)
        return results
    }

    /// The next page of a search, from `SearchResults.continuation`.
    public func searchMore(_ token: String) async throws -> SearchResults {
        let json = try await post("search", client: .web, body: ["continuation": token])
        var results = SearchParser.results(from: json)
        results.continuation = ContinuationParser.token(in: json)
        return results
    }

    /// Up to 10 completions for what you've typed so far.
    public func suggestions(for query: String) async throws -> [String] {
        var components = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "youtube"),
            URLQueryItem(name: "ds", value: "yt"),
            URLQueryItem(name: "hl", value: hl),
            URLQueryItem(name: "gl", value: gl),
            URLQueryItem(name: "q", value: query),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(ClientProfile.web.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: request)
        return SuggestionParser.suggestions(from: data)
    }

    /// Playlists only: the same search with YouTube's "Type: Playlist" filter.
    public func searchPlaylists(_ query: String) async throws -> [Playlist] {
        let json = try await post("search", client: .web, body: ["query": query, "params": "EgIQAw=="])
        return SearchParser.results(from: json).playlists
    }

    /// One tab of a channel's page, with its name, avatar and subscriber count.
    public func channel(id: String, tab: ChannelTab) async throws -> ChannelPage {
        let json = try await post("browse", client: .web, body: ["browseId": id, "params": tab.params])
        var page = ChannelPageParser.parse(json, channelId: id, tab: tab)
        page.continuation = ContinuationParser.token(in: json)
        return page
    }

    /// The next page of a channel tab, from `ChannelPage.continuation`.
    public func channelMore(_ channel: Channel, tab: ChannelTab, token: String) async throws -> ChannelPage {
        let json = try await post("browse", client: .web, body: ["continuation": token])
        var page = ChannelPageParser.parse(json, channelId: channel.id, tab: tab, knownName: channel.name)
        page.continuation = ContinuationParser.token(in: json)
        return page
    }

    /// A playlist's details and its first 100 videos.
    public func playlist(id: String) async throws -> PlaylistPage {
        let json = try await post("browse", client: .web, body: ["browseId": "VL" + id])
        let parsed = PlaylistParser.parse(json, id: id)
        return PlaylistPage(playlist: parsed.playlist, videos: parsed.videos, continuation: ContinuationParser.token(in: json))
    }

    /// The next 100 videos of a playlist, from `PlaylistPage.continuation`.
    public func playlistMore(_ token: String) async throws -> PlaylistPage {
        let json = try await post("browse", client: .web, body: ["continuation": token])
        let parsed = PlaylistParser.parse(json, id: "")
        return PlaylistPage(playlist: parsed.playlist, videos: parsed.videos, continuation: ContinuationParser.token(in: json))
    }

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

    /// Videos YouTube suggests next to `videoId`.
    public func related(videoId: String) async throws -> [Video] {
        let json = try await post("next", client: .web, body: ["videoId": videoId])
        return RelatedParser.videos(from: json).filter { $0.id != videoId }
    }

    /// Up next and the comments token for a video page, in one request.
    public func watchNext(videoId: String) async throws -> WatchNext {
        let json = try await post("next", client: .web, body: ["videoId": videoId])
        return WatchNext(
            related: RelatedParser.videos(from: json).filter { $0.id != videoId },
            commentsToken: CommentParser.firstToken(in: json)
        )
    }

    /// A page of comments, from `WatchNext.commentsToken` or `CommentsPage.continuation`.
    public func comments(_ token: String) async throws -> CommentsPage {
        let json = try await post("next", client: .web, body: ["continuation": token])
        return CommentParser.page(from: json)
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
