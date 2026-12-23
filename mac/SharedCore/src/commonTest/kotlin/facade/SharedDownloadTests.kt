package facade

import io.github.aedev.flow.shared.SharedDownloadQueue
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedDownloadTests {
    @Test
    fun startsWaitingDownloadsUpToTheLimit() {
        val start =
            SharedDownloadQueue.toStart(
                ids = listOf("a", "b", "c", "d"),
                states = listOf("DOWNLOADING", "PAUSED", "PENDING", "PENDING"),
                running = setOf("a"),
                limit = 2,
                held = emptySet(),
            )
        assertEquals(listOf("c"), start)
    }
}
