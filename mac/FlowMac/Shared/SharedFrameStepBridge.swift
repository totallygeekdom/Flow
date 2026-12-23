import FlowShared

/// Android's frame-step arithmetic (FrameStepPolicy).
enum FrameStep {
    static func target(from position: Double, duration: Double, frameRate: Float, forward: Bool) -> Double? {
        SharedFrameStep.shared.target(position: position, duration: duration,
                                      frameRate: frameRate, forward: forward)?.doubleValue
    }
}
