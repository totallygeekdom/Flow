import AVFoundation
import VideoToolbox

extension AVPlayerLayer {
    /// The frame it's showing, when it can say: a paused or finished video, mostly. A second layer
    /// on such a video may never be given one of its own.
    func displayedFrame() -> CGImage? {
        guard let buffer = copyDisplayedPixelBuffer() else { return nil }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        return image
    }
}
