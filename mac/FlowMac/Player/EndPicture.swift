import AppKit
import SwiftUI

/// What a finished video shows, the same on its page, on the move and in the mini player: its
/// last frame, or its thumbnail when there's none to be had or it's black. A new picture of the
/// player is given no frame at all once the video has ended.
struct EndPicture: View {
    @Environment(PlayerController.self) private var controller

    var body: some View {
        if let picture = controller.endPicture {
            Color.black
                .overlay { Image(decorative: picture, scale: 1).resizable().scaledToFit() }
                .allowsHitTesting(false)
        }
    }
}

extension PlayerController {
    /// Gets the picture ready as the video ends, so that nothing has to wait for it later.
    func makeEndPicture() {
        let id = info?.video.id
        let frame = surfaces.allObjects.lazy
            .filter { $0.window != nil && !$0.bounds.isEmpty }
            .compactMap { $0.playerLayer.displayedFrame() }
            .first
        if let frame, !frame.isBlack {
            endPicture = frame
            return
        }
        guard let url = info?.video.thumbnailURL else { return }
        Task { @MainActor in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let picture = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  hasEnded, info?.video.id == id else { return }
            endPicture = picture
        }
    }
}

private extension CGImage {
    /// Nothing to see in it: a video that fades out ends like this.
    var isBlack: Bool {
        var pixels = [UInt8](repeating: 0, count: 64)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 8, height: 8, bitsPerComponent: 8,
                                    bytesPerRow: 8, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(self, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return pixels.allSatisfy { $0 < 24 }
    }
}
