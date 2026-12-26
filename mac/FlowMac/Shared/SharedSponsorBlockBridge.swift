import Foundation
import FlowShared

/// Swift types around Android's SponsorBlock logic (SharedSponsorBlock in the shared engine).
@MainActor
final class SponsorBlockEngine {
    private let shared = SharedSponsorBlock()

    func configure(enabled: Bool, startsOff: Bool, actions: [String: String]) {
        shared.configure(enabled: enabled, startsOff: startsOff, actions: actions)
    }

    func load(_ videoId: String) { shared.load(videoId: videoId) }
    var submittableCategories: [String] { shared.submittableCategories }

    func submit(videoId: String, start: Double, end: Double, category: String, userId: String) async -> Bool {
        let accepted = try? await shared.submit(videoId: videoId, startSeconds: Float(start), endSeconds: Float(end),
                                                category: category, userId: userId)
        return accepted?.boolValue == true
    }
    func reset() { shared.reset() }

    var segments: [SponsorSegment] { shared.segments.map(Self.segment) }
    var isOffForVideo: Bool { shared.isOffForVideo }

    func setOffForVideo(_ off: Bool, at seconds: Double) {
        shared.setOffForVideo(off: off, positionMs: Int64(seconds * 1000))
    }

    func tick(at seconds: Double) -> SponsorTick { Self.tick(shared.tick(positionMs: Int64(seconds * 1000))) }
    func targetForSeek(to seconds: Double) -> SponsorTick { Self.tick(shared.targetForSeek(positionMs: Int64(seconds * 1000))) }

    func buttonSegment(at seconds: Double, ended: Bool) -> SponsorSegment? {
        shared.buttonSegment(positionMs: Int64(seconds * 1000), ended: ended).map(Self.segment)
    }

    /// Where the skip button jumps to, in seconds.
    func useButton(_ id: String) -> Double? {
        let target = shared.useButton(uuid: id)
        return target < 0 ? nil : Double(target) / 1000
    }

    private static func segment(_ s: SharedSponsorSegment) -> SponsorSegment {
        SponsorSegment(id: s.uuid, category: s.category, start: s.startSeconds, end: s.endSeconds, isPoint: s.isPoint)
    }

    private static func tick(_ t: SharedSponsorTick) -> SponsorTick {
        SponsorTick(
            seekTo: t.seekToMs < 0 ? nil : Double(t.seekToMs) / 1000,
            skipped: t.skippedCategory,
            notice: t.noticeCategory,
            mute: t.mute < 0 ? nil : t.mute == 1
        )
    }
}
