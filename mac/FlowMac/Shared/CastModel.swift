import FlowCore
import FlowShared
import Foundation
import Observation

/// Android's "Cast to TV" (DLNA / UPnP), which lives in the shared engine (FlowCast).
@MainActor
@Observable
final class CastModel {
    static let shared = CastModel()

    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
    }

    private(set) var devices: [Device] = []
    private(set) var isDiscovering = false
    /// The renderer a video is playing on.
    private(set) var castingTo: Device?
    var isCasting: Bool { castingTo != nil }

    /// Held while casting: the TV fetches the video from this Mac, which mustn't doze off.
    @ObservationIgnored private var awake: NSObjectProtocol?

    private init() {
        FlowCast.shared.observe { [weak self] state in
            // The shared engine calls this on the main thread.
            MainActor.assumeIsolated { self?.apply(state) }
        }
    }

    private func apply(_ state: SharedCastState) {
        devices = state.devices.map { Device(id: $0.id, name: $0.name) }
        isDiscovering = state.isDiscovering
        castingTo = state.castingTo.map { Device(id: $0.id, name: $0.name) }
        if isCasting, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Casting to a TV")
        } else if !isCasting, let held = awake {
            ProcessInfo.processInfo.endActivity(held)
            awake = nil
        }
    }

    func startDiscovery() { FlowCast.shared.startDiscovery() }

    func stopDiscovery() { FlowCast.shared.stopDiscovery() }

    func disconnect() { FlowCast.shared.disconnect() }

    /// Sends the video to the TV and pauses it here, as Android does.
    func cast(to device: Device, video: CoreVideo, controller: PlayerController) {
        Task {
            var sent = false
            if !LocalMedia.isLocal(video.id) {
                let answer = try? await FlowCast.shared.cast(
                    deviceId: device.id, videoId: video.id, title: video.title,
                    audioTrackId: controller.audioTrackID ?? "",
                    stableVolume: UserDefaults.profile.bool(forKey: "videoStableVolume"))
                sent = answer?.boolValue == true
            }
            if sent {
                controller.pause()
            } else {
                controller.announce("This video can't be cast")
            }
        }
    }
}
