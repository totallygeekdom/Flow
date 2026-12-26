package io.github.aedev.flow.shared

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SharedDailyLimitTests {
    @Test
    fun warnsStopsAndStartsOverTheNextDay() {
        // On a Mac these are real UserDefaults, which still hold the last run's tally.
        listOf("dailyTallyDay", "dailyTallyPlayedMs", "dailyTallyExtraMs", "dailyTallyWarned", "dailyTallyReached")
            .forEach { KeyValueStore.set(it, null) }
        KeyValueStore.set("dailyLimit", true)
        KeyValueStore.set("dailyLimitMinutes", 15L)
        val minute = 60_000L
        assertNull(FlowDailyLimit.played(9 * minute, today = 100))
        assertEquals("WARN", FlowDailyLimit.played(minute, today = 100))
        assertEquals("REACHED", FlowDailyLimit.played(5 * minute, today = 100))
        assertTrue(FlowDailyLimit.changeNeedsWait(false, 15, today = 100))
        FlowDailyLimit.keepWatching(today = 100)
        assertNull(FlowDailyLimit.played(minute, today = 100))
        assertNull(FlowDailyLimit.played(minute, today = 101))
        assertEquals(minute, FlowDailyLimit.playedTodayMs(today = 101))
        KeyValueStore.set("dailyLimit", false)
    }
}
