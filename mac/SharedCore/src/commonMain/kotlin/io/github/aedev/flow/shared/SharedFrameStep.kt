package io.github.aedev.flow.shared

import io.github.aedev.flow.player.FrameStepPolicy

/** Android's FrameStepPolicy, in seconds for AVPlayer. */
object SharedFrameStep {
    /**
     * Where a step lands, or null when Android's policy says it wouldn't move. The distance is
     * exactly one frame: the policy rounds it down to whole milliseconds (33 for 33.3), and since
     * AVPlayer shows the frame that contains a time, that would now and then not move at all.
     */
    fun target(position: Double, duration: Double, frameRate: Float, forward: Boolean): Double? {
        FrameStepPolicy.stepTarget((position * 1000).toLong(), (duration * 1000).toLong(), frameRate, forward)
            ?: return null
        val rate =
            frameRate.takeIf { it >= FrameStepPolicy.MIN_FRAME_RATE && it <= FrameStepPolicy.MAX_FRAME_RATE }
                ?: FrameStepPolicy.FALLBACK_FRAME_RATE
        val frame = 1.0 / rate
        // A hair over, so a step from exactly the start of a frame still clears it.
        val distance = frame * 1.01
        return (if (forward) position + distance else position - frame * 0.99).coerceIn(0.0, duration)
    }
}
