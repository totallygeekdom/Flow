// A finished video: what a second picture of its player, like the one that travels to the mini
// player, has to show. Runs in an invisible window, with a short clip it makes itself.
// Run from mac/ with `sh scripts/ended-check/run.sh`.

import AppKit
import AVFoundation

/// Writes a one-second white clip, long enough to play to its end.
func makeClip() async throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180,
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<30 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        memset(CVPixelBufferGetBaseAddress(buffer!), 255, CVPixelBufferGetDataSize(buffer!))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
    }
    input.markAsFinished()
    await writer.finishWriting()
    return url
}

@MainActor func surface(_ player: AVPlayer, in window: NSWindow) -> AVPlayerLayer {
    let layer = AVPlayerLayer(player: player)
    layer.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
    let view = NSView(frame: layer.frame)
    view.wantsLayer = true
    view.layer?.addSublayer(layer)
    window.contentView?.addSubview(view)
    return layer
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let clip = try await makeClip()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderFrontRegardless()
    let player = AVPlayer(url: clip)
    player.isMuted = true
    let page = surface(player, in: window)
    player.play()
    try await Task.sleep(for: .seconds(3))
    print("finished: \(player.timeControlStatus == .paused), at \(player.currentTime().seconds)s")
    print("page's picture ready: \(page.isReadyForDisplay)")
    let second = surface(player, in: window)
    try await Task.sleep(for: .milliseconds(240))
    print("second picture ready within 240 ms: \(second.isReadyForDisplay)")
    try await Task.sleep(for: .seconds(2))
    print("second picture ready after 2 s more: \(second.isReadyForDisplay)")
    try? FileManager.default.removeItem(at: clip)
    exit(0)
}
app.run()
