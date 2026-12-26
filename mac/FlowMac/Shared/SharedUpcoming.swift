import Foundation
import FlowShared

/// A premiere or scheduled stream still to come.
struct Premiere: Equatable {
    /// Nil when YouTube gives no time.
    let start: Date?
    let title: String
    let channelName: String
}

enum SharedUpcoming {
    /// Nil when the video isn't waiting to start.
    static func premiere(videoId: String) async -> Premiere? {
        guard let found = try? await FlowUpcoming.shared.premiere(videoId: videoId) else { return nil }
        let start = found.startMillis > 0 ? Date(timeIntervalSince1970: Double(found.startMillis) / 1000) : nil
        return Premiere(start: start, title: found.title, channelName: found.channelName)
    }
}
