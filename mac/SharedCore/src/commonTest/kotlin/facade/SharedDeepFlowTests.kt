package io.github.aedev.flow.shared

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SharedDeepFlowTests {
    @Test
    fun switchesItselfOffWhenItsTimeIsUp() {
        // On a Mac these are real UserDefaults, which still hold the last run's choices.
        listOf("deepFlowSaveToHistory", "deepFlowExpireHours", "watchHistoryPaused").forEach { KeyValueStore.set(it, null) }
        FlowDeepFlow.setActive(true)
        assertTrue(FlowDeepFlow.isActive())
        assertTrue(FlowDeepFlow.blocksWatchHistory())
        KeyValueStore.set("deepFlowSaveToHistory", true)
        assertFalse(FlowDeepFlow.blocksWatchHistory())
        // Four hours by default: started five hours ago, it is over.
        KeyValueStore.set("deepFlowActivatedAt", 1L)
        assertFalse(FlowDeepFlow.isActive())
        assertNull(FlowDeepFlow.remainingMs())
        KeyValueStore.set("deepFlowExpireHours", 0L)
        FlowDeepFlow.setActive(true)
        KeyValueStore.set("deepFlowActivatedAt", 1L)
        assertTrue(FlowDeepFlow.isActive())
        FlowDeepFlow.setActive(false)
        KeyValueStore.set("watchHistoryPaused", true)
        assertTrue(FlowDeepFlow.blocksWatchHistory())
        KeyValueStore.set("watchHistoryPaused", null)
    }
}
