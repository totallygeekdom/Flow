/// Something you did with a video or channel, for FlowNeuro to learn from.
public enum Interaction: Sendable {
    /// Opened a video. `progress` is how much was watched (0...1) once you leave it.
    case watched(progress: Double)
    /// Left within the first 10% of a video.
    case skipped
    /// Liked or saved for later: strong positive evidence.
    case liked
    case notInterested
    case disliked
    case subscribed
    case unsubscribed
}
