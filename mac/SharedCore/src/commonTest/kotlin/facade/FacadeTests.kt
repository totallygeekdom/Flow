package facade

import io.github.aedev.flow.shared.durationSeconds
import kotlin.test.Test
import kotlin.test.assertEquals

class FacadeTests {
    @Test
    fun durations() {
        assertEquals(245, durationSeconds("4:05"))
        assertEquals(3723, durationSeconds("1:02:03"))
        assertEquals(0, durationSeconds("LIVE"))
        assertEquals(0, durationSeconds(null))
    }
}
