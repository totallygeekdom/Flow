import AVFoundation
import FlowCore
import Network
import SwiftUI

/// Android's "Autoplay on Home": the video you stop on plays muted, right on its card. The card is
/// picked and timed as Android's HomePreviewSelection, HomePreviewGate and HomePreviewViewModel do.
@MainActor
@Observable
final class HomePreviewModel {
    /// The card being previewed.
    private(set) var activeID: String?
    /// True once there's a picture to show over the thumbnail.
    private(set) var showsVideo = false
    private(set) var isMuted = true
    @ObservationIgnored private(set) var player: AVPlayer?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var selection: Task<Void, Never>?
    /// Previews that ran out don't start again this session.
    @ObservationIgnored private var done: Set<String> = []
    @ObservationIgnored private var stoppedAt: [String: Double] = [:]
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var isExpensiveNetwork = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private static let dwell = Duration.seconds(1)
    private static let resolveLead = Duration.milliseconds(500)
    private static let longest = Duration.seconds(60)

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive
            Task { @MainActor in self?.isExpensiveNetwork = expensive }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    deinit { monitor.cancel() }

    /// Android's gate, with the Mac's version of each condition.
    private var mayPlay: Bool {
        let setting = UserDefaults.standard.string(forKey: "feedAutoplay") ?? "OFF"
        if setting == "OFF" || (setting == "WIFI_ONLY" && isExpensiveNetwork) { return false }
        if NSWorkspace.shared.isVoiceOverEnabled { return false }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return false }
        let heat = ProcessInfo.processInfo.thermalState
        return heat != .serious && heat != .critical
    }

    /// Where the cards are now, in the visible part of the list. Scrolling keeps changing this, so a
    /// new card is only picked once it has settled.
    func layout(_ frames: [String: CGRect], height: CGFloat, allowed: Bool) {
        selection?.cancel()
        guard allowed, mayPlay, height > 0 else { return stop() }
        // A card already playing goes on until less than half of it is in view.
        if let activeID, (frames[activeID].map { Self.visible($0, height: height) } ?? 0) < 0.5 { stop() }
        selection = Task {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            // The first card at least 80% in view whose top is in the top 40%.
            let pick = frames
                .filter { $0.value.minY < height * 0.4 && Self.visible($0.value, height: height) >= 0.8 }
                .min { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }?.key
            start(pick)
        }
    }

    private static func visible(_ frame: CGRect, height: CGFloat) -> CGFloat {
        guard frame.height > 0 else { return 0 }
        return max(min(frame.maxY, height) - max(frame.minY, 0), 0) / frame.height
    }

    private func start(_ id: String?) {
        guard id != activeID else { return }
        stop()
        guard let id, !done.contains(id) else { return }
        activeID = id
        task = Task { await run(id) }
    }

    private func run(_ id: String) async {
        do {
            try await Task.sleep(for: Self.dwell - Self.resolveLead)
            async let info = SharedEngine.player(videoId: id)
            try await Task.sleep(for: Self.resolveLead)
            let found = try await info
            guard !found.isLive, let url = found.bestMuxed?.url ?? found.hlsManifestURL, activeID == id else { return }
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": SharedEngine.streamUserAgent],
            ])
            let item = AVPlayerItem(asset: asset)
            item.preferredMaximumResolution = CGSize(width: 854, height: 480)
            let player = AVPlayer(playerItem: item)
            player.isMuted = isMuted
            if let resume = stoppedAt[id], let duration = found.video.duration, resume < duration - 3 {
                await player.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
            }
            try Task.checkCancellation()
            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
            ) { [weak self] _ in Task { @MainActor in self?.finish(id) } }
            self.player = player
            player.play()
            showsVideo = true
            try await Task.sleep(for: Self.longest)
            finish(id)
        } catch is CancellationError {
        } catch {
            done.insert(id)
        }
    }

    private func finish(_ id: String) {
        guard activeID == id else { return }
        done.insert(id)
        stop()
        stoppedAt[id] = nil
        // Still the card in the spot: remember it so it isn't picked up again.
        activeID = id
    }

    func stop() {
        task?.cancel()
        task = nil
        if let player, let activeID { stoppedAt[activeID] = player.currentTime().seconds }
        player?.pause()
        player = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        showsVideo = false
        activeID = nil
    }

    /// Home is gone, or can't preview just now.
    func release() {
        selection?.cancel()
        stop()
    }

    /// `id` is being opened: where its preview had got to, if it was playing.
    func openAt(_ id: String) -> Double? {
        let position = activeID == id ? player?.currentTime().seconds : nil
        release()
        guard let position, position >= 1 else { return nil }
        return position
    }

    /// The choice holds for later previews this session.
    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }
}

/// Where each card that can be previewed sits.
struct PreviewFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The preview's picture, drawn over one card's thumbnail. Clicks pass through to the card.
struct PreviewSurface: View {
    let videoId: String
    @Environment(HomePreviewModel.self) private var preview: HomePreviewModel?

    var body: some View {
        if let preview, preview.activeID == videoId, preview.showsVideo, let player = preview.player {
            PlayerLayerView(player: player)
                .allowsHitTesting(false)
        }
    }
}

private struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}
