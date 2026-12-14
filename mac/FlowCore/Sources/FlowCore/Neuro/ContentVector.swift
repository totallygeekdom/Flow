import Foundation

// A Swift port of the core of FlowNeuro, the Android app's on-device
// recommendation engine (app/src/main/java/io/github/aedev/flow/data/recommendation).
// The maths below (learning, similarity, blending) follows NeuroVectorMath.kt
// closely. Feature extraction is a simplified version of NeuroTokenizer.kt.

/// What a video is about, or what you like, as numbers.
///
/// `topics` maps words and two-word phrases to weights. The three scalars
/// run from 0 to 1: duration (short to long), pacing (calm to hyped) and
/// complexity (simple to dense). Same fields as `ContentVector` on Android.
public struct ContentVector: Codable, Sendable, Equatable {
    public var topics: [String: Double] = [:]
    public var duration: Double = 0.5
    public var pacing: Double = 0.5
    public var complexity: Double = 0.5
    public var isLive: Double = 0

    public init(topics: [String: Double] = [:], duration: Double = 0.5, pacing: Double = 0.5,
                complexity: Double = 0.5, isLive: Double = 0) {
        self.topics = topics
        self.duration = duration
        self.pacing = pacing
        self.complexity = complexity
        self.isLive = isLive
    }

    var magnitude: Double { topics.values.reduce(0) { $0 + $1 * $1 }.squareRoot() }
}

/// How quickly a vector learns and forgets (NeuroVectorMath.Horizon).
public struct Horizon: Sendable {
    /// Watches needed to make a topic strong.
    public let saturation: Double
    /// Watches after which old evidence counts half.
    public let halfLife: Double
    public let maxTopics: Int

    /// Months of watching.
    public static let longTerm = Horizon(saturation: 30, halfLife: 600, maxTopics: 300)
    /// The last evening or so.
    public static let recent = Horizon(saturation: 3, halfLife: 25, maxTopics: 60)
}

/// Vector maths ported from NeuroVectorMath.kt.
public enum NeuroMath {
    static let topicSimilarityWeight = 0.70
    static let durationSimilarityWeight = 0.10
    static let pacingSimilarityWeight = 0.10
    static let complexitySimilarityWeight = 0.10
    static let scalarOnlyDamp = 0.3
    static let evidencePruneThreshold = 0.005
    public static let recentShare = 0.25
    static let maxWeight = 0.999999

    /// Adds a positive event of `strength` (1 = one full watch) to `current`.
    /// Old topics fade by the horizon's half-life; the video's topics grow
    /// towards 1 with diminishing returns.
    public static func learn(_ current: ContentVector, video: ContentVector, strength: Double,
                             horizon: Horizon, scalarRate: Double) -> ContentVector {
        let keep = pow(0.5, strength / horizon.halfLife)
        var topics: [String: Double] = [:]
        for (key, weight) in current.topics {
            let decayed = 1 - pow(1 - min(weight, maxWeight), keep)
            if decayed >= evidencePruneThreshold || video.topics[key] != nil { topics[key] = decayed }
        }
        for (key, share) in video.topics {
            let remaining = 1 - min(topics[key] ?? 0, maxWeight)
            topics[key] = 1 - remaining * exp(-strength * share / horizon.saturation)
        }

        func scalar(_ from: Double, _ to: Double) -> Double {
            min(max(from + (to - from) * scalarRate * pow(1 - from, 2), 0), 1)
        }
        var result = current
        result.topics = cap(topics, to: horizon.maxTopics)
        result.duration = scalar(current.duration, video.duration)
        result.pacing = scalar(current.pacing, video.pacing)
        result.complexity = scalar(current.complexity, video.complexity)
        result.isLive = scalar(current.isLive, video.isLive)
        return result
    }

    /// Keeps the `limit` strongest topics.
    static func cap(_ topics: [String: Double], to limit: Int) -> [String: Double] {
        guard topics.count > limit else { return topics }
        return Dictionary(uniqueKeysWithValues: topics.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) })
    }

    /// How alike `user` and `content` are: 70% topic overlap (cosine
    /// similarity) plus 30% for similar duration, pacing and complexity.
    public static func similarity(_ user: ContentVector, _ content: ContentVector) -> Double {
        let scalarScore =
            (1 - abs(user.duration - content.duration)) * durationSimilarityWeight +
            (1 - abs(user.pacing - content.pacing)) * pacingSimilarityWeight +
            (1 - abs(user.complexity - content.complexity)) * complexitySimilarityWeight

        var dot = 0.0
        for (key, value) in content.topics {
            if let match = user.topics[key] { dot += value * match }
        }
        guard dot > 0 else { return scalarScore * scalarOnlyDamp }
        let magnitudes = user.magnitude * content.magnitude
        let topicSimilarity = magnitudes > 0 ? dot / magnitudes : 0
        return topicSimilarity * topicSimilarityWeight + scalarScore
    }

    /// The taste used for ranking: long-term and recent, each scaled to unit
    /// length, with recent making up a quarter.
    public static func blend(longTerm: ContentVector, recent: ContentVector, recentShare: Double = recentShare) -> ContentVector {
        let recentLength = recent.magnitude
        guard recentLength > 0 else { return longTerm }
        let longLength = longTerm.magnitude
        var topics: [String: Double] = [:]
        if longLength > 0 {
            for (key, weight) in longTerm.topics { topics[key] = weight / longLength * (1 - recentShare) }
        }
        for (key, weight) in recent.topics { topics[key, default: 0] += weight / recentLength * recentShare }
        var result = longTerm
        result.topics = topics
        return result
    }
}
