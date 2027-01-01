package recap

import io.github.aedev.flow.data.stats.DeviceDayTime
import io.github.aedev.flow.data.stats.LinkedWatchTime
import io.github.aedev.flow.data.stats.VideoMonthRecord
import io.github.aedev.flow.data.stats.VideoStatsSnapshot
import io.github.aedev.flow.shared.compat.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/** The watch time the Mac shares with linked devices, and what it keeps of theirs. */
class LinkedWatchTimeTests {
    private var ledger = VideoStatsSnapshot()
    private val time = LinkedWatchTime(File(Files.createTempDirectory("watch").toString())) { ledger }

    private fun watched(vararg days: Pair<Int, Long>) =
        VideoStatsSnapshot(months = mapOf("2026-12" to VideoMonthRecord(dayMs = days.toMap())))

    @Test
    fun sendsOwnDaysAndKeepsOthers() = runBlocking {
        ledger = watched(23 to 60_000L)
        val own = time.ownDays("Mac", "1").single()
        assertEquals("2026-12-23" to 60_000L, own.date to own.videoMs)

        val phone = DeviceDayTime("phone", "2026-11-02", "Pixel", 5_000L, 2_000L, "1")
        time.receive(listOf(phone, own, phone.copy(videoMs = 4_000L)))
        assertEquals(listOf(phone), time.otherDays())
    }

    @Test
    fun anImportedRecapIsNotSentBack() = runBlocking {
        ledger = watched(23 to 60_000L)
        time.imported(ledger)
        assertEquals(emptyList(), time.ownDays("Mac", "1"))
        ledger = watched(23 to 90_000L, 24 to 1_000L)
        assertEquals(listOf(30_000L, 1_000L), time.ownDays("Mac", "2").map { it.videoMs })
    }
}
