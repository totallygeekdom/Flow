import Foundation

/// What FlowNeuro has learned about you. Field names match `UserBrain` on
/// Android so step 4 (sync) can map between them.
public struct UserBrain: Codable, Sendable, Equatable {
    /// Long-term taste: months of watching.
    public var globalVector = ContentVector()
    /// Short-term taste: the last evening or so.
    public var recentVector = ContentVector()
    /// Channel key -> 0...1, starting at 0.5 (neutral).
    public var channelScores: [String: Double] = [:]
    public var totalInteractions = 0
    /// How many watched videos used each topic key, for IDF weighting.
    public var idfWordFrequency: [String: Int] = [:]
    public var idfTotalDocuments = 0
    /// Video id -> furthest progress (0...1).
    public var watchHistoryMap: [String: Double] = [:]
    /// Videos you marked "Not interested", never shown again.
    public var suppressedVideoIds: Set<String> = []
    public var blockedChannels: Set<String> = []

    public init() {}
}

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

/// The recommendation engine. A value type: every change returns through
/// `mutating` methods, and the app saves the brain afterwards.
public struct FlowNeuro: Sendable {
    public private(set) var brain: UserBrain

    static let neutralChannelScore = 0.5
    static let subscriptionRate = 0.08
    static let subscriptionSeedWeight = 0.25
    static let scalarRate = 0.05

    public init(brain: UserBrain = UserBrain()) {
        self.brain = brain
    }

    public var hasLearnedAnything: Bool { !brain.globalVector.topics.isEmpty }

    // MARK: Learning

    public mutating func record(_ interaction: Interaction, video: Video, description: String? = nil) {
        let channel = video.channelKey
        switch interaction {
        case .watched(let progress):
            let progress = min(max(progress, 0), 1)
            brain.watchHistoryMap[video.id] = max(brain.watchHistoryMap[video.id] ?? 0, progress)
            // A click alone is weak evidence; a full watch is a strength of 1.
            let strength = 0.15 + 0.85 * progress
            let vector = vector(for: video, description: description)
            brain.globalVector = NeuroMath.learn(brain.globalVector, video: vector, strength: strength,
                                                 horizon: .longTerm, scalarRate: Self.scalarRate)
            brain.recentVector = NeuroMath.learn(brain.recentVector, video: vector, strength: strength,
                                                 horizon: .recent, scalarRate: Self.scalarRate)
            nudgeChannel(channel, towards: 1, rate: 0.1 * strength)
            countDocument(vector)
            brain.totalInteractions += 1
        case .liked:
            // Like Android's LIKED: stronger than one full watch.
            let vector = vector(for: video, description: description)
            brain.globalVector = NeuroMath.learn(brain.globalVector, video: vector, strength: 1.5,
                                                 horizon: .longTerm, scalarRate: Self.scalarRate)
            brain.recentVector = NeuroMath.learn(brain.recentVector, video: vector, strength: 1.5,
                                                 horizon: .recent, scalarRate: Self.scalarRate)
            nudgeChannel(channel, towards: 1, rate: 0.15)
        case .skipped:
            nudgeChannel(channel, towards: 0, rate: 0.05)
            brain.totalInteractions += 1
        case .notInterested:
            brain.suppressedVideoIds.insert(video.id)
            nudgeChannel(channel, towards: 0, rate: 0.3)
        case .disliked:
            brain.suppressedVideoIds.insert(video.id)
            nudgeChannel(channel, towards: 0, rate: 0.2)
        case .subscribed:
            nudgeChannel(channel, towards: 1, rate: Self.subscriptionRate * 4)
            // Seed the channel's name as a weak topic so its kind of content surfaces.
            let seed = ContentVector(topics: Dictionary(
                NeuroTokenizer.tokenize(video.channelName).map { ($0, Self.subscriptionSeedWeight) },
                uniquingKeysWith: max
            ))
            if !seed.topics.isEmpty {
                brain.globalVector = NeuroMath.learn(brain.globalVector, video: seed, strength: 0.5,
                                                     horizon: .longTerm, scalarRate: 0)
            }
        case .unsubscribed:
            nudgeChannel(channel, towards: Self.neutralChannelScore, rate: 0.5)
        }
    }

    public mutating func blockChannel(_ channelKey: String) {
        brain.blockedChannels.insert(channelKey)
    }

    public mutating func reset() {
        brain = UserBrain()
    }

    private mutating func nudgeChannel(_ key: String, towards target: Double, rate: Double) {
        let current = brain.channelScores[key] ?? Self.neutralChannelScore
        brain.channelScores[key] = min(max(current + (target - current) * rate, 0), 1)
    }

    private mutating func countDocument(_ vector: ContentVector) {
        brain.idfTotalDocuments += 1
        for key in vector.topics.keys { brain.idfWordFrequency[key, default: 0] += 1 }
        // Keep the table bounded: drop keys seen only once when it grows large.
        if brain.idfWordFrequency.count > 5_000 {
            brain.idfWordFrequency = brain.idfWordFrequency.filter { $0.value > 1 }
        }
    }

    func vector(for video: Video, description: String? = nil) -> ContentVector {
        NeuroTokenizer.vector(for: video, description: description,
                              documentFrequency: brain.idfWordFrequency, totalDocuments: brain.idfTotalDocuments)
    }

    // MARK: Ranking

    /// Orders `candidates` by how likely you are to enjoy them.
    ///
    /// Score = 60% taste similarity + 25% channel affinity + 10% freshness
    /// + 5% for channels you subscribe to. Watched, suppressed and blocked
    /// videos are removed, and no channel appears more than twice in a row.
    public func rank(_ candidates: [Video], subscribedChannels: Set<String> = [], now: Date = .now) -> [Video] {
        let taste = NeuroMath.blend(longTerm: brain.globalVector, recent: brain.recentVector)
        var seen = Set<String>()
        let scored: [(video: Video, score: Double)] = candidates.compactMap { video in
            guard seen.insert(video.id).inserted,
                  !brain.suppressedVideoIds.contains(video.id),
                  !brain.blockedChannels.contains(video.channelKey),
                  (brain.watchHistoryMap[video.id] ?? 0) < 0.9 else { return nil }
            return (video, score(video, taste: taste, subscribed: subscribedChannels, now: now))
        }
        return diversify(scored.sorted { $0.score > $1.score }.map(\.video))
    }

    func score(_ video: Video, taste: ContentVector, subscribed: Set<String>, now: Date) -> Double {
        let similarity = hasLearnedAnything ? NeuroMath.similarity(taste, vector(for: video)) : 0.5
        let channel = brain.channelScores[video.channelKey] ?? Self.neutralChannelScore
        let freshness: Double = {
            guard let published = video.publishedAt else { return 0.3 }
            let days = max(now.timeIntervalSince(published) / 86_400, 0)
            return exp(-days / 7)
        }()
        let subscribedBonus = subscribed.contains(video.channelKey) ? 1.0 : 0.0
        return 0.60 * similarity + 0.25 * channel + 0.10 * freshness + 0.05 * subscribedBonus
    }

    /// Moves a video down when the two before it are from the same channel.
    func diversify(_ videos: [Video]) -> [Video] {
        var remaining = videos
        var result: [Video] = []
        while !remaining.isEmpty {
            let lastTwo = result.suffix(2).map(\.channelKey)
            let blocked = lastTwo.count == 2 && lastTwo[0] == lastTwo[1] ? lastTwo[0] : nil
            let index = remaining.firstIndex { $0.channelKey != blocked } ?? 0
            result.append(remaining.remove(at: index))
        }
        return result
    }

    // MARK: Discovery

    /// Search queries that may find new videos you'd like, from your
    /// strongest recurring interests.
    public func discoveryQueries(limit: Int = 3) -> [String] {
        let taste = NeuroMath.blend(longTerm: brain.globalVector, recent: brain.recentVector)
        return recurringTopics(in: taste, limit: limit)
    }

    /// Your top interests, for showing on the Home page.
    public func topInterests(limit: Int = 8) -> [String] {
        recurringTopics(in: brain.globalVector, limit: limit)
    }

    /// Topics ranked by weight times how many watched videos share them, so
    /// "redstone" from three videos beats "infinitely powerful" from one.
    /// A two-word phrase only counts once it shows up in at least two
    /// videos; until then the single words stand in for it. Words already
    /// covered by a chosen phrase are skipped.
    func recurringTopics(in vector: ContentVector, limit: Int) -> [String] {
        func documents(_ key: String) -> Int { max(brain.idfWordFrequency[key] ?? 1, 1) }
        let ranked = vector.topics
            .filter { !$0.key.contains(" ") || documents($0.key) >= 2 }
            .sorted { $0.value * Double(min(documents($0.key), 5)) > $1.value * Double(min(documents($1.key), 5)) }
            .map(\.key)
        var chosen: [String] = []
        for key in ranked where chosen.count < limit {
            let words = Set(key.split(separator: " ").map(String.init))
            let covered = chosen.contains { existing in
                let existingWords = Set(existing.split(separator: " ").map(String.init))
                return !words.isDisjoint(with: existingWords)
            }
            if !covered { chosen.append(key) }
        }
        return chosen
    }
}
