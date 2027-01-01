@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)

package io.github.aedev.flow.shared

import io.github.aedev.flow.data.audio.eq.EqSpatialSound
import io.github.aedev.flow.player.audio.eq.SpatialStage
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.get
import kotlinx.cinterop.set
import kotlinx.cinterop.toCPointer

/**
 * Android's spatial sound, run over the Mac player's buffers. One per audio tap, and only the
 * audio thread calls it. Nothing is allocated per buffer.
 */
class SharedSpatial(private val sampleRate: Int) {
    private val stage = SpatialStage(sampleRate)
    private val frame = DoubleArray(2)
    private var level = -1

    /**
     * Replaces the left and right samples in place. [left] and [right] are the addresses of each
     * channel's first float, [stride] the floats from one frame to the next, and [wanted] what
     * `FlowEqualizer.spatialLevel` answered.
     */
    fun process(wanted: Int, left: Long, right: Long, stride: Int, frames: Int) {
        if (wanted != level) {
            val sound = EqSpatialSound.entries.getOrNull(wanted) ?: EqSpatialSound.OFF
            // As on Android, the first setting is at once and every later one glides over 20 ms.
            stage.setTarget(sound, if (level < 0) 0 else (sampleRate * 0.02).toInt().coerceAtLeast(1))
            level = wanted
        }
        if (stage.isIdle) return
        val l = left.toCPointer<FloatVar>() ?: return
        val r = right.toCPointer<FloatVar>() ?: return
        for (i in 0 until frames) {
            frame[0] = l[i * stride].toDouble()
            frame[1] = r[i * stride].toDouble()
            stage.process(frame)
            l[i * stride] = frame[0].toFloat()
            r[i * stride] = frame[1].toFloat()
        }
    }
}
