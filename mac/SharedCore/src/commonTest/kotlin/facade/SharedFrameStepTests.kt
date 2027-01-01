package facade

import io.github.aedev.flow.shared.SharedFrameStep
import kotlin.math.floor
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SharedFrameStepTests {
    /** Every click moves one frame, even when the video says 30 and really runs at 29.97. */
    @Test
    fun eachStepMovesOneFrame() {
        val real = 1001.0 / 30000.0
        for (forward in listOf(true, false)) {
            var time = 100 * real + real / 2
            var frame = 100
            repeat(20) {
                time = SharedFrameStep.target(time, 60.0, 30f, forward)!!
                frame += if (forward) 1 else -1
                assertEquals(frame, floor(time / real).toInt())
            }
        }
    }

    @Test
    fun staysPutAtTheEnds() {
        assertNull(SharedFrameStep.target(0.0, 60.0, 30f, false))
        assertNull(SharedFrameStep.target(60.0, 60.0, 30f, true))
    }
}
