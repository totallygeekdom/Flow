import Foundation
import FlowCore
import FlowShared

/// Android's FlowNeuro (from mac/SharedCore): the Mac tells it what you do, and reads your
/// interests back. Home runs it through FlowHome.
///
/// The engine keeps its brain in ~/Library/Application Support/Flow/SharedNeuro, in the Android
/// app's format.
///
/// Swift sees every Kotlin `suspend fun` as `async throws`. The Kotlin side runs one call
/// at a time, so these can be called from anywhere.
enum SharedRecommendations {
    private static let support = ProfileStorage.directory
    private static let directory = support.appendingPathComponent("SharedNeuro", isDirectory: true)
    /// What the Mac's earlier Swift engine learned.
    private static let swiftBrain = support.appendingPathComponent("brain.json")

    /// Writes what FlowNeuro still has waiting to be saved.
    static func awaitWrites() async throws {
        try await SharedNeuro.shared.awaitWrites()
    }

    /// Loads the brain the first time; later calls return at once.
    private static func started() async throws -> SharedNeuro {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await SharedNeuro.shared.start(directory: directory.path)
        await swiftBrainMerge.value
        return SharedNeuro.shared
    }

    /// Runs once per launch, and every call waits for it, so nothing can slip in before it.
    private static let swiftBrainMerge = Task { await mergeSwiftBrain() }

    /// Adds what the retired Swift engine knew to the shared one. What the shared one knew before
    /// is kept in brain.before-merge.json (Android's format). The Swift file is renamed, never
    /// deleted; if something fails it stays where it is and the next launch tries again.
    private static func mergeSwiftBrain() async {
        guard let json = try? String(contentsOf: swiftBrain, encoding: .utf8) else { return }
        // A backup import replaces what the Mac learned, so don't add the old learning back.
        if ImportSnapshot.replacedRecommendations(in: support.appendingPathComponent("Before Imports", isDirectory: true)) {
            retireSwiftBrain(as: "brain.replaced.json")
            return
        }
        do {
            let copy = support.appendingPathComponent("brain.before-merge.json")
            // An earlier attempt's copy is the older one, so keep it.
            if !FileManager.default.fileExists(atPath: copy.path) {
                let before = try await SharedNeuro.shared.exportBrain()
                try Data(before.utf8).write(to: copy, options: .atomic)
            }
            if try await SharedNeuro.shared.adoptSwiftBrain(json: json).boolValue {
                retireSwiftBrain(as: "brain.merged.json")
            }
        } catch {
            print("Shared FlowNeuro: merging the old brain failed: \(error)")
        }
    }

    /// Renames brain.json, if it's still there, so it's never merged later.
    private static func retireSwiftBrain(as name: String) {
        try? FileManager.default.moveItem(at: swiftBrain, to: support.appendingPathComponent(name))
    }

    static func interests(limit: Int) async throws -> [String] {
        Array(try await started().interests().prefix(limit))
    }

    /// The interest categories Android offers.
    static var topicCatalog: [(name: String, topics: [String])] {
        SharedNeuro.shared.topicCatalog.map { (name: $0.name, topics: $0.topics) }
    }

    static func topicPreferences() async throws -> (interests: [String], blocked: [String]) {
        let found = try await started().topicPreferences()
        return (found.interests, found.blocked)
    }

    static func setInterest(_ topic: String, followed: Bool) async throws {
        try await started().setInterest(topic: topic, followed: followed)
    }

    static func setTopicBlocked(_ topic: String, blocked: Bool) async throws {
        try await started().setTopicBlocked(topic: topic, blocked: blocked)
    }

    static func forgetTopics(_ keys: [String]) async throws {
        try await started().forgetTopics(keys: keys)
    }

    static func needsOnboarding() async throws -> Bool {
        try await started().needsOnboarding().boolValue
    }

    static func completeOnboarding(_ topics: [String]) async throws {
        try await started().completeOnboarding(topics: topics)
    }

    static func totalInteractions() async throws -> Int {
        Int(try await started().totalInteractions().int32Value)
    }

    /// Teaches the engine what you did.
    static func record(_ interaction: CoreInteraction, video: CoreVideo, description: String?) async throws {
        let neuro = try await started()
        let shared = sharedVideo(video)
        switch interaction {
        case .watched(let progress):
            try await neuro.record(video: shared, interaction: .watched, percentWatched: Float(progress), description: description ?? "")
        case .skipped:
            try await neuro.record(video: shared, interaction: .skipped, percentWatched: 0, description: description ?? "")
        case .liked:
            try await neuro.record(video: shared, interaction: .liked, percentWatched: 0, description: description ?? "")
        case .notInterested:
            try await neuro.notInterested(video: shared)
        case .disliked:
            try await neuro.record(video: shared, interaction: .disliked, percentWatched: 0, description: description ?? "")
        case .subscribed, .unsubscribed:
            guard let channelId = video.channelId else { return }
            try await neuro.subscriptionChanged(channelId: channelId, channelName: video.channelName, subscribed: interaction.isSubscribe)
        }
    }

    /// Android counts opening a video as a click.
    static func opened(_ video: CoreVideo) async throws {
        try await started().record(video: sharedVideo(video), interaction: .click, percentWatched: 0, description: "")
    }

    /// What one of the video menu's actions taught, so Undo can take it back.
    struct Lesson: @unchecked Sendable {
        fileprivate let revision: SharedRevision
        /// What "Mark as repetitive" rested, when it has a name.
        var subject: String? { revision.subject }
    }

    static func turnDown(_ video: CoreVideo) async throws -> Lesson {
        Lesson(revision: try await started().notInterested(video: sharedVideo(video)))
    }

    static func rest(_ video: CoreVideo) async throws -> Lesson {
        Lesson(revision: try await started().repetitive(video: sharedVideo(video)))
    }

    static func like(_ video: CoreVideo) async throws -> Lesson {
        Lesson(revision: try await started().recordRevertible(video: sharedVideo(video), interaction: .liked, percentWatched: 0))
    }

    static func watched(_ video: CoreVideo, played: Double) async throws -> Lesson {
        Lesson(revision: try await started().recordRevertible(video: sharedVideo(video), interaction: .watched,
                                                             percentWatched: Float(played)))
    }

    static func revert(_ lesson: Lesson) async throws {
        try await started().revert(revision: lesson.revision)
    }

    static func searched(_ query: String) async throws {
        try await started().searched(query: query)
    }

    static func reset() async throws {
        try await started().reset()
        retireSwiftBrain(as: "brain.replaced.json")
    }

    /// Everything the engine has learned, in Android's backup format.
    static func exportBrain() async throws -> String {
        try await started().exportBrain()
    }

    /// What Your taste shows. The Mac keeps blocked channels in its library, so it says which.
    static func tasteDetails(blockedChannelIds: [String]) async throws -> TasteDetails {
        let found = try await started().tasteDetails(blockedChannelIds: blockedChannelIds)
        func topic(_ topic: SharedTasteTopic) -> TasteTopic {
            TasteTopic(id: topic.id, label: topic.label, evidence: Int(topic.evidence), forgets: topic.forgets)
        }
        func group(_ group: SharedTasteGroup) -> TasteGroup {
            TasteGroup(id: group.id, label: group.label, share: Double(group.share), evidence: Int(group.evidence),
                       members: group.members.map(topic), keys: group.keys)
        }
        return TasteDetails(
            persona: TastePersona(title: found.personaTitle, summary: found.personaDescription, icon: found.personaIcon),
            maturity: Double(found.maturity),
            profile: found.profile.map { Double($0.floatValue) },
            now: found.now.map { Double($0.floatValue) },
            picks: found.picks.map(topic),
            groups: found.groups.map(group),
            allGroups: found.allGroups.map(group),
            favoured: found.channelsFavoured.map { TasteChannel(id: $0.id, name: $0.name, score: $0.score) },
            counts: [
                ("Interactions", Int(found.interactions)), ("Topics", Int(found.topics)), ("Channels", Int(found.channels)),
                ("History", Int(found.history)), ("Feed Memory", Int(found.feedMemory)),
                ("Suppressed", Int(found.suppressed)), ("Shorts Seen", Int(found.shortsSeen)),
            ],
            recentQueries: found.recentQueries,
            starterSearches: found.starterSearches)
    }

    /// The searches Discover channels offers.
    static func channelSearches() async throws -> [String] { try await started().channelSearches() }

    static func neighbourChannels() async throws -> [NeighbourSuggestion] {
        try await FlowHome.shared.neighbourChannels().map {
            NeighbourSuggestion(id: $0.id, name: $0.name, pointers: $0.pointerNames)
        }
    }

    static func clearNeighbours() async throws { try await FlowHome.shared.clearNeighbours() }

    static func rememberedChannels() async throws -> [TasteChannel] {
        try await FlowHome.shared.rememberedChannels().map { TasteChannel(id: $0.id, name: $0.name, score: $0.score) }
    }

    static func forgetChannel(_ id: String) async throws { try await FlowHome.shared.forgetChannel(channelId: id) }
    static func clearChannelMemory() async throws { try await FlowHome.shared.clearChannelMemory() }

    /// Replaces what the engine has learned. False, changing nothing, if `json` isn't a brain.
    static func importBrain(_ json: String) async throws -> Bool {
        let imported = try await started().importBrain(json: json).boolValue
        if imported { retireSwiftBrain(as: "brain.replaced.json") }
        return imported
    }

    static func sharedVideo(_ video: CoreVideo) -> SharedVideo {
        SharedVideo(
            id: video.id,
            title: video.title,
            channelName: video.channelName,
            channelId: video.channelId ?? "",
            thumbnailUrl: video.thumbnailURL?.absoluteString ?? "",
            durationSeconds: Int32(video.duration ?? 0),
            viewCount: Int64(video.viewCount ?? 0),
            uploadDate: video.publishedText ?? "",
            isShort: video.isShort,
            isLive: false,
            channelThumbnailUrl: video.channelThumbnailURL?.absoluteString ?? ""
        )
    }
}

private extension CoreInteraction {
    var isSubscribe: Bool {
        if case .subscribed = self { return true }
        return false
    }
}

/// A channel as Your taste lists it.
struct TasteChannel: Identifiable {
    let id: String
    let name: String
    let score: Double
}

struct TastePersona {
    let title: String
    let summary: String
    let icon: String
}

/// A learned interest or one of your picks. `evidence` counts the watches, likes and searches behind it.
struct TasteTopic: Identifiable {
    let id: String
    let label: String
    let evidence: Int
    /// What removing it forgets.
    var forgets: [String] = []
}

/// Interests that go together. `share` is its weight against the strongest group, 0 to 1.
struct TasteGroup: Identifiable {
    let id: String
    let label: String
    let share: Double
    let evidence: Int
    let members: [TasteTopic]
    /// What removing the whole group forgets.
    var keys: [String] = []
}

/// A channel listed next to several of yours, which are its `pointers`.
struct NeighbourSuggestion: Identifiable {
    let id: String
    let name: String
    let pointers: [String]
}

/// What Your taste shows about how the engine sees you.
struct TasteDetails {
    var persona: TastePersona?
    var maturity = 0.0
    var profile: [Double] = []
    var now: [Double] = []
    var picks: [TasteTopic] = []
    var groups: [TasteGroup] = []
    var allGroups: [TasteGroup] = []
    var favoured: [TasteChannel] = []
    var counts: [(name: String, value: Int)] = []
    var recentQueries: [String] = []
    var starterSearches: [String] = []
}
