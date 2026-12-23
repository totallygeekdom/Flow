import SwiftUI
import AVFoundation
import CoreImage

/// The current picture's colors, very soft: behind the player for Android's "Ambient glow", and in
/// place of the black bars for "Ambient mode". It reads a tiny copy of the frame now and then.
struct AmbientPicture: View {
    @Environment(PlayerController.self) private var controller
    /// Android's "Ambient motion": false glides ("Smooth"), true follows quickly ("Responsive").
    @AppStorage("videoAmbientResponsive") private var responsive = false
    @State private var frame: CGImage?
    @State private var sampler = FrameSampler()

    var body: some View {
        ZStack {
            if let frame {
                Image(decorative: frame, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .blur(radius: 40)
            }
        }
        .allowsHitTesting(false)
        .task(id: responsive) {
            let interval: Double = responsive ? 0.2 : 1
            while !Task.isCancelled {
                if let next = sampler.sample(controller.player) {
                    withAnimation(.linear(duration: interval)) { frame = next }
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
        .onDisappear { sampler.detach() }
    }
}

@MainActor
private final class FrameSampler {
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 32,
        kCVPixelBufferHeightKey as String: 18,
    ])
    private weak var item: AVPlayerItem?
    private let context = CIContext()

    func sample(_ player: AVPlayer) -> CGImage? {
        if player.currentItem !== item {
            detach()
            item = player.currentItem
            item?.add(output)
        }
        guard let item,
              let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        return context.createCGImage(image, from: image.extent)
    }

    func detach() {
        item?.remove(output)
        item = nil
    }
}
