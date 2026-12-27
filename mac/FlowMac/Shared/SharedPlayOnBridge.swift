import FlowShared
import Foundation

/// Kotlin's view of the player for "Play on". Kotlin calls from the background, so every call
/// hops to the main actor, where `PlayOnModel` does the work.
final class PlayOnPlayerBridge: NSObject, PlayOnPlayer {
    private let model: PlayOnModel

    init(model: PlayOnModel) {
        self.model = model
    }

    func snapshot() async throws -> PlayOnSnapshot { await model.snapshot() }
    func open(video: PlayOnVideo) async throws -> KotlinBoolean { KotlinBoolean(bool: await model.open(video)) }
    func isReady(videoId: String) async throws -> KotlinBoolean { KotlinBoolean(bool: await model.isReady(videoId)) }

    func setQueue(videos: [PlayOnVideo], index: Int32, startPlayback: Bool) async throws {
        await model.setQueue(videos, index: Int(index), startPlayback: startPlayback)
    }

    func unnamedUpcoming() async throws -> [String] { await model.unnamedUpcoming() }
    func name(video: PlayOnVideo) async throws { await model.name(video) }
    func play() async throws { await model.play() }
    func pause() async throws { await model.pause() }
    func seek(positionMs: Int64) async throws { await model.seek(seconds: Double(positionMs) / 1000) }
    func next() async throws { await model.next() }
    func previous() async throws { await model.previous() }
    func setVolume(percent: Int32) async throws { SystemVolume.set(percent: Int(percent)) }
    func letGo() async throws { await model.letGo() }
}

/// What Kotlin tells the screen.
final class PlayOnScreenBridge: NSObject, PlayOnListener {
    private let model: PlayOnModel

    init(model: PlayOnModel) {
        self.model = model
    }

    func changed(state: PlayOnState) {
        Task { @MainActor [model] in model.state = state }
    }

    func controlledBy(message: String) {
        Task { @MainActor [model] in model.announce(message) }
    }
}
