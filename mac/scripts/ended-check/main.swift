// The picture that travels between the video's page and the mini player: for a paused, playing and
// finished video, from a file and streamed, whether the frame on screen can be had (the app's own
// FrameGrab.swift) and how soon a second layer on the player has one of its own. Runs in an
// invisible window. Run from mac/ with `sh scripts/ended-check/run.sh`.

import AppKit
import AVFoundation

/// Writes a three-second white clip.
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
    for frame in 0..<90 {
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

@MainActor func pause(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
}

@MainActor var failures = 0

@MainActor func run(_ name: String, _ url: URL, _ state: String, in window: NSWindow) async {
    let player = AVPlayer(url: url)
    player.isMuted = true
    let page = surface(player, in: window)
    for _ in 0..<100 where player.currentItem?.status != .readyToPlay { await pause(0.1) }
    player.play()
    await pause(1)
    switch state {
    case "paused":
        player.pause()
        await pause(3)
    case "finished":
        if let length = player.currentItem?.duration.seconds, length.isFinite, length > 5 {
            await player.seek(to: CMTime(seconds: length - 2, preferredTimescale: 600))
        }
        await pause(5)
    default:
        break
    }
    let still = page.displayedFrame()
    let second = surface(player, in: window)
    var waited = 0
    while !second.isReadyForDisplay, waited < 2000 {
        await pause(0.016)
        waited += 16
    }
    let own = second.isReadyForDisplay ? "after \(waited) ms" : "never (2 s)"
    let size = still.map { "\($0.width)x\($0.height)" } ?? "none"
    // Something has to be there to draw: the frame on screen, or soon one of its own.
    let drawable = still != nil || (second.isReadyForDisplay && waited <= 240)
    if !drawable { failures += 1 }
    print("\(drawable ? "ok  " : "FAIL") \(name), \(state): frame on screen \(size), second layer's own \(own), "
          + "at \(Int(player.currentTime().seconds))s, rate \(player.rate)")
    player.pause()
    window.contentView?.subviews.forEach { $0.removeFromSuperview() }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let clip = try await makeClip()
    // Apple's public sample stream.
    let stream = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8")!
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderFrontRegardless()
    for (name, url) in [("file", clip), ("streamed", stream)] {
        for state in ["paused", "playing", "finished"] {
            await run(name, url, state, in: window)
        }
    }
    try? FileManager.default.removeItem(at: clip)
    print(failures == 0 ? "all passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
