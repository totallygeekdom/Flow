package facade

import io.github.aedev.flow.shared.SharedNeuro
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SharedOnboardingTests {
    @Test
    fun setupIsNeededUntilItIsFinished() = runBlocking {
        SharedNeuro.start("build/test-onboarding")
        SharedNeuro.reset()
        assertTrue(SharedNeuro.needsOnboarding())

        val topics = listOf("Chess", "Cooking", "Astronomy")
        SharedNeuro.completeOnboarding(topics)

        assertFalse(SharedNeuro.needsOnboarding())
        assertEquals(topics.toSet(), SharedNeuro.topicPreferences().interests.toSet())
    }
}
