package io.github.aedev.flow.shared

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class SharedTopicTests {
    @Test
    fun interestsAndBlocksAreKeptByTheEngine() = runTest {
        SharedNeuro.start("build/test-topics")
        assertTrue(SharedNeuro.topicCatalog.isNotEmpty())
        SharedNeuro.setInterest("Woodworking", true)
        SharedNeuro.setTopicBlocked("  ASMR ", true)
        var found = SharedNeuro.topicPreferences()
        assertTrue("Woodworking" in found.interests)
        assertTrue("asmr" in found.blocked)
        SharedNeuro.setInterest("Woodworking", false)
        SharedNeuro.setTopicBlocked("asmr", false)
        found = SharedNeuro.topicPreferences()
        assertFalse("Woodworking" in found.interests)
        assertFalse("asmr" in found.blocked)
    }
}
