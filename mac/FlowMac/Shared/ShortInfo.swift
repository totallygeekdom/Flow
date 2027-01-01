import FlowCore

/// One Short in full: the feed only names each Short, the rest is read when it comes into view.
struct ShortInfo {
    var video: Video
    var likeCount: Int?
    var commentCount: Int?
    /// The sound it uses, or "".
    var sound: String
    /// The longer video this Short was cut from, when it names one.
    var linkedVideo: Video?
    var description: String
    var commentsToken: String?
    var commentsTurnedOff: Bool
}

/// What happens when a Short ends. The raw values are Android's.
enum ShortsPlaybackMode: String, CaseIterable, Identifiable {
    case loop
    case once
    case autoNext = "auto_next"
    case interval = "auto_interval"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loop: "Loop (repeat current short)"
        case .once: "Play once (stop at the end)"
        case .autoNext: "Auto Play Next (advance to next short)"
        case .interval: "Auto-scroll after custom time"
        }
    }
}
