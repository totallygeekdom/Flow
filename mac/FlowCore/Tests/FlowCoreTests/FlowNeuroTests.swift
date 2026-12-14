import XCTest
@testable import FlowCore

final class FlowNeuroTests: XCTestCase {
    private func video(_ id: String, _ title: String, channel: String = "Chan", duration: Double = 600) -> Video {
        Video(id: id, title: title, channelName: channel, channelId: "UC_" + channel, duration: duration)
    }

    func testTokenizerDropsStopWordsAndStemsPlurals() {
        XCTAssertEqual(NeuroTokenizer.tokenize("The BEST Minecraft Builds of 2026!"), ["minecraft", "build"])
        XCTAssertEqual(NeuroTokenizer.keys("Minecraft speedrun world record").phrases,
                       ["minecraft speedrun", "speedrun world", "world record"])
    }

    func testVectorIsUnitLengthWithScalarsInRange() {
        let vector = NeuroTokenizer.vector(for: video("a", "Lo-fi beats to study and relax", duration: 3600))
        XCTAssertEqual(vector.magnitude, 1, accuracy: 1e-9)
        XCTAssertLessThan(vector.pacing, 0.5, "'study' is a calm word")
        XCTAssertGreaterThan(vector.duration, 0.8)
    }

    func testLearnGrowsWatchedTopicsWithDiminishingReturns() {
        let target = ContentVector(topics: ["minecraft": 1])
        var vector = ContentVector()
        var previousGain = Double.infinity
        for _ in 0..<5 {
            let before = vector.topics["minecraft"] ?? 0
            vector = NeuroMath.learn(vector, video: target, strength: 1, horizon: .recent, scalarRate: 0.05)
            let gain = vector.topics["minecraft"]! - before
            XCTAssertLessThan(gain, previousGain)
            previousGain = gain
        }
        XCTAssertLessThan(vector.topics["minecraft"]!, 1)
    }

    func testLearnForgetsUnrelatedTopicsSlowly() {
        let start = ContentVector(topics: ["chess": 0.5])
        let learned = NeuroMath.learn(start, video: ContentVector(topics: ["cooking": 1]), strength: 1,
                                      horizon: .longTerm, scalarRate: 0)
        XCTAssertLessThan(learned.topics["chess"]!, 0.5)
        XCTAssertGreaterThan(learned.topics["chess"]!, 0.49)
    }

    func testSimilarityPrefersSharedTopics() {
        let user = ContentVector(topics: ["minecraft": 0.8, "redstone": 0.5])
        let related = ContentVector(topics: ["minecraft": 1])
        let unrelated = ContentVector(topics: ["cooking": 1])
        XCTAssertGreaterThan(NeuroMath.similarity(user, related), NeuroMath.similarity(user, unrelated))
    }

    func testRankingFollowsWhatYouWatch() {
        var neuro = FlowNeuro()
        for index in 0..<5 {
            neuro.record(.watched(progress: 1), video: video("m\(index)", "Minecraft redstone tutorial part \(index)", channel: "Builder"))
        }
        let candidates = [
            video("c1", "Easy pasta recipe for dinner", channel: "Cook"),
            video("m9", "Minecraft redstone computer", channel: "Other"),
            video("m0", "Minecraft redstone tutorial part 0", channel: "Builder"),
        ]
        let ranked = neuro.rank(candidates)
        XCTAssertEqual(ranked.first?.id, "m9")
        XCTAssertFalse(ranked.contains { $0.id == "m0" }, "already watched")
    }

    func testNotInterestedHidesVideo() {
        var neuro = FlowNeuro()
        let unwanted = video("x", "Something")
        neuro.record(.notInterested, video: unwanted)
        XCTAssertTrue(neuro.rank([unwanted]).isEmpty)
    }

    func testDiversifyAvoidsThreeInARowFromOneChannel() {
        let neuro = FlowNeuro()
        let videos = ["a", "b", "c"].map { video($0, $0, channel: "Same") } + [video("d", "d", channel: "Other")]
        XCTAssertEqual(neuro.diversify(videos).map(\.id), ["a", "b", "d", "c"])
    }

    func testDiscoveryQueriesComeFromStrongestInterests() {
        var neuro = FlowNeuro()
        for index in 0..<3 {
            neuro.record(.watched(progress: 1), video: video("v\(index)", "Chess opening traps"))
        }
        let queries = neuro.discoveryQueries(limit: 2)
        XCTAssertFalse(queries.isEmpty)
        XCTAssertTrue(queries.allSatisfy { $0.contains("chess") || $0.contains("opening") || $0.contains("trap") })
    }

    func testInterestsPreferTopicsSharedAcrossVideos() {
        var neuro = FlowNeuro()
        neuro.record(.watched(progress: 0.5), video: video("a", "42 Weird Minecraft Redstone Tricks"))
        neuro.record(.watched(progress: 0.5), video: video("b", "I made redstone infinitely powerful"))
        neuro.record(.watched(progress: 0.5), video: video("c", "10 Most SATISFYING Redstone Machines"))
        let interests = neuro.topInterests(limit: 3)
        XCTAssertEqual(interests.first, "redstone")
        XCTAssertFalse(interests.contains("infinitely powerful"), "a phrase from one video isn't an interest yet")
        XCTAssertEqual(neuro.discoveryQueries(limit: 1), ["redstone"])
    }

    func testTokenizerDropsLinksAndBareNumbers() {
        let words = NeuroTokenizer.tokenize("10 Most SATISFYING Redstone Machines https://www.patreon.com/purplers 2024")
        XCTAssertEqual(words, ["satisfying", "redstone", "machine"])
    }
}
