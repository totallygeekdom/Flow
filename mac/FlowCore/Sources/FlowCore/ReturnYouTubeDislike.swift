import Foundation

/// Like and dislike counts from Return YouTube Dislike (returnyoutubedislikeapi.com), the same
/// service Android Flow asks. YouTube itself no longer publishes dislike counts.
public enum ReturnYouTubeDislike {
    public struct Votes: Decodable, Equatable, Sendable {
        public var likes: Int
        public var dislikes: Int
    }

    public static func votes(for videoId: String) async -> Votes? {
        guard var parts = URLComponents(string: "https://returnyoutubedislikeapi.com/Votes") else { return nil }
        parts.queryItems = [URLQueryItem(name: "videoId", value: videoId)]
        guard let url = parts.url,
              // Android gives up after 5 seconds.
              let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Votes.self, from: data)
    }
}
