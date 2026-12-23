package facade

import io.github.aedev.flow.data.notes.NoteMoments
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedNoteTests {
    @Test
    fun findsTheTimesInANote() {
        val moments = NoteMoments.timeline("1:05 - the good part\nand 0:30 intro, not 1:99", 120_000)
        assertEquals(listOf(30_000L, 65_000L), moments.map { it.positionMs })
        assertEquals("the good part", moments.last().label)
    }
}
