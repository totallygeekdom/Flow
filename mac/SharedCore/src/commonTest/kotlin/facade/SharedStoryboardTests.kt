package facade

import io.github.aedev.flow.shared.SharedStoryboard
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SharedStoryboardTests {
    // One level: 160×90 pictures, 30 of them, 5×5 to a sheet, one every 2 seconds.
    private val spec = "https://i.ytimg.com/sb/id/storyboard3_L\$L/\$N.jpg|160#90#30#5#5#2000#M\$M#sig"

    @Test
    fun findsTheTileForAPosition() {
        val tile = SharedStoryboard(spec, 60_000).frame(54_000, 160)!!
        assertEquals("https://i.ytimg.com/sb/id/storyboard3_L0/M1.jpg&sigh=sig", tile.sheetUrl)
        assertEquals(320, tile.left)
        assertEquals(0, tile.top)
    }

    @Test
    fun laysTheStripAroundThePlayhead() {
        val frames = SharedStoryboard(spec, 60_000).strip(20_000, 200.0, 400.0, 45.0, 160)
        assertTrue(frames.any { it.left == 200.0 })
    }
}
