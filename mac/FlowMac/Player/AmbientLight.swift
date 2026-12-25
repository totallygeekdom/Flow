import SwiftUI
import AppKit
import AVFoundation
import CoreImage

/// The current picture's colors, very soft: behind the player for Android's "Ambient glow", and in
/// place of the black bars for "Ambient mode". It reads a tiny copy of the frame now and then and
/// fades from the last one, as Android does.
///
/// The softening happens on the tiny copy and Core Animation does the fading, so nothing the size
/// of the player is ever blurred on screen, and the page around it isn't redrawn for it.
struct AmbientPicture: View {
    /// How far a soft-edged picture reaches past the box it lights, as parts of that box.
    static let glowReach = CGSize(width: (32.0 + 2 * AmbientView.margin) / 32.0,
                                  height: (18.0 + 2 * AmbientView.margin) / 18.0)

    /// Fades out at its edges, for the glow around the player.
    var softEdges = false
    var opacity: Float = 1

    @Environment(PlayerController.self) private var controller
    /// Android's "Ambient motion": false glides ("Smooth"), true follows quickly ("Responsive").
    @AppStorage("videoAmbientResponsive") private var responsive = false

    var body: some View {
        AmbientLayer(player: controller.player, interval: responsive ? 0.2 : 1,
                     softEdges: softEdges, opacity: opacity)
            .allowsHitTesting(false)
    }
}

/// Where the player is on screen, for the glow drawn behind the page. A class of its own, so that
/// scrolling moves the glow without redrawing the page.
@Observable
final class GlowAnchor {
    var player = CGRect.zero
}

/// Android's page glow: its own layer behind the whole page, following the player as it scrolls.
/// Inside the scrolling page it was cut off flat under the title bar.
struct PageGlow: View {
    let anchor: GlowAnchor

    var body: some View {
        GeometryReader { space in
            let origin = space.frame(in: .global).origin
            let player = anchor.player
            if player.width > 0 {
                AmbientPicture(softEdges: true, opacity: 0.7)
                    .frame(width: player.width * AmbientPicture.glowReach.width,
                           height: player.height * AmbientPicture.glowReach.height)
                    .position(x: player.midX - origin.x, y: player.midY - origin.y)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .allowsHitTesting(false)
    }
}

private struct AmbientLayer: NSViewRepresentable {
    let player: AVPlayer
    let interval: Double
    let softEdges: Bool
    let opacity: Float

    func makeNSView(context: Context) -> AmbientView { AmbientView() }

    func updateNSView(_ view: AmbientView, context: Context) {
        view.alphaValue = CGFloat(opacity)
        view.follow(player, every: interval, softEdges: softEdges)
    }

    static func dismantleNSView(_ view: AmbientView, coordinator: ()) {
        view.stop()
    }
}

private final class AmbientView: NSView {
    /// Pixels of fade added around the 32 by 18 copy for a soft edge. The blur fades out over three
    /// times its radius, so anything less leaves a straight line where the picture is cut.
    static let margin = 4.0
    private static let context = CIContext()

    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 32,
        kCVPixelBufferHeightKey as String: 18,
    ])
    private weak var item: AVPlayerItem?
    private weak var player: AVPlayer?
    private var interval = 1.0
    private var softEdges = false
    private var task: Task<Void, Never>?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Nothing draws here but the picture set below.
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resize
        layer?.magnificationFilter = .linear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func follow(_ player: AVPlayer, every interval: Double, softEdges: Bool) {
        self.player = player
        self.softEdges = softEdges
        guard task == nil || interval != self.interval else { return }
        self.interval = interval
        task?.cancel()
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.sample()
                // A new video has no picture for a moment, so ask again soon until the first one.
                let waiting = self?.layer?.contents == nil
                try? await Task.sleep(for: .seconds(waiting ? 0.1 : interval))
            }
        }
    }

    // Names of the animations, not settings.
    private static let fade = "contents"
    private static let appearance = "appear"

    func stop() {
        task?.cancel()
        task = nil
        item?.remove(output)
        item = nil
    }

    private func sample() {
        if player?.currentItem !== item {
            item?.remove(output)
            item = player?.currentItem
            item?.add(output)
        }
        // Nothing new (paused) keeps the last picture.
        guard let item, let layer,
              let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return }
        let picture = CIImage(cvPixelBuffer: buffer)
        let soft = softEdges
            ? picture.applyingGaussianBlur(sigma: 1.2)
            : picture.clampedToExtent().applyingGaussianBlur(sigma: 1.5)
        let area = softEdges ? picture.extent.insetBy(dx: -Self.margin, dy: -Self.margin) : picture.extent
        guard let image = Self.context.createCGImage(soft, from: area) else { return }

        if let old = layer.presentation()?.contents ?? layer.contents {
            let fade = CABasicAnimation(keyPath: "contents")
            fade.fromValue = old
            fade.toValue = image
            fade.duration = interval
            layer.add(fade, forKey: Self.fade)
        } else {
            // The first picture fades in where it will stay.
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.duration = 0.3
            layer.add(appear, forKey: Self.appearance)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}
