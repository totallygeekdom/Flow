import AppKit
import AVFoundation
import CoreImage
import FlowCore
import UniformTypeIdentifiers

/// Android's "Save frame": the picture on screen, saved as an image.
extension PlayerController {
    /// Takes the frame showing now and asks where to put it.
    func saveFrame() async {
        let title = info?.video.title ?? "Frame"
        let stamp = Video.format(seconds: currentTime) ?? "0:00"
        guard let image = await currentFrame(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            frameMessage = "No frame to capture yet"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let name = "\(title) \(stamp)".components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = String(name.prefix(120)) + ".png"
        panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
            frameMessage = "Frame saved"
        } catch {
            frameMessage = "Couldn't save the frame"
        }
    }

    /// Asks the player for the picture it's showing. An output only starts delivering a moment
    /// after it's attached, so this tries a few times.
    private func currentFrame() async -> CGImage? {
        guard let item = player.currentItem else { return nil }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        item.add(output)
        defer { item.remove(output) }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(60))
            if let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) {
                let picture = CIImage(cvPixelBuffer: buffer)
                return CIContext().createCGImage(picture, from: picture.extent)
            }
        }
        return nil
    }
}
