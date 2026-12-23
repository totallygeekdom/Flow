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
    private static let support = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Flow", isDirectory: true)
    private static let directory = support.appendingPathComponent("SharedNeuro", isDirectory: true)
    /// What the Mac's earlier Swift engine learned.
    private static let swiftBrain = support.appendingPathComponent("brain.json")

    /// Loads the brain the first time; later calls return at once.
    private static func started() async throws -> SharedNeuro {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await SharedNeuro.shared.start(directory: directory.path)
        try await adoptSwiftBrain()
        return SharedNeuro.shared
    }

    /// Once: adds what the retired Swift engine knew to the shared one. The file is then renamed,
    /// never deleted. If it can't be read it stays where it is.
    private static func adoptSwiftBrain() async throws {
        guard let json = try? String(contentsOf: swiftBrain, encoding: .utf8) else { return }
        guard try await SharedNeuro.shared.adoptSwiftBrain(json: json).boolValue else { return }
        try? FileManager.default.moveItem(at: swiftBrain, to: support.appendingPathComponent("brain.merged.json"))
    }

    static func interests(limit: Int) async throws -> [String] {
        Array(try await started().interests().prefix(limit))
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

    static func searched(_ query: String) async throws {
        try await started().searched(query: query)
    }

    static func reset() async throws {
        try await started().reset()
    }

    /// Everything the engine has learned, in Android's backup format.
    static func exportBrain() async throws -> String {
        try await started().exportBrain()
    }

    /// Replaces what the engine has learned. False, changing nothing, if `json` isn't a brain.
    static func importBrain(_ json: String) async throws -> Bool {
        try await started().importBrain(json: json).boolValue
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
