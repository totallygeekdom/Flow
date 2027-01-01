package facade

import io.github.aedev.flow.shared.FlowProfiles
import io.github.aedev.flow.shared.compat.File
import kotlinx.coroutines.test.runTest
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FlowProfilesTests {
    private val directory = "build/tmp/profiles-${Random.nextInt(0, Int.MAX_VALUE)}"
    private val file = File(File(directory), "datastore/profiles_registry.json")

    @Test
    fun aMacThatNeverHadProfilesRunsAsDefaultAndWritesNothingUntilAsked() = runTest {
        val profiles = FlowProfiles(directory)
        assertTrue(profiles.running().isDefault)
        assertFalse(file.exists())

        val state = profiles.load()
        assertEquals(1, state.profiles.size)
        assertEquals(state.defaultId, state.activeId)
        assertEquals("", state.profiles.single().name)
        assertEquals(state.defaultId, FlowProfiles(directory).running().id)
    }

    @Test
    fun aSwitchIsWhatTheNextLaunchRunsAs() = runTest {
        val profiles = FlowProfiles(directory)
        val other = assertNotNull(profiles.add(" Kids ", "teal", "emoji", "🎮"))
        assertEquals("Kids", other.name)
        assertTrue(profiles.setActive(other.id))

        val next = FlowProfiles(directory)
        val running = next.running()
        assertEquals(other.id, running.id)
        assertFalse(running.isDefault)
        assertTrue(running.afterSwitch)
        assertTrue(next.finishPostSwitch())
        assertFalse(next.finishPostSwitch())
        assertEquals("teal", next.load().profiles.last().colorKey)
    }

    @Test
    fun theDefaultAndTheRunningProfileStay() = runTest {
        val profiles = FlowProfiles(directory)
        val other = assertNotNull(profiles.add("Work", "blue", "initial", ""))
        val default = profiles.load().defaultId
        assertFalse(profiles.remove(default))
        assertTrue(profiles.setActive(other.id))
        assertFalse(profiles.remove(other.id))
        assertFalse(profiles.rename(other.id, "  "))
        assertTrue(profiles.setActive(default))
        assertTrue(profiles.remove(other.id))
        assertEquals(listOf(default), profiles.load().profiles.map { it.id })
    }

    @Test
    fun thereAreAtMostTwenty() = runTest {
        val profiles = FlowProfiles(directory)
        repeat(19) { assertNotNull(profiles.add("P$it", "blue", "initial", "")) }
        assertNull(profiles.add("One too many", "blue", "initial", ""))
    }

    @Test
    fun aBrokenListFallsBackToDefault() = runTest {
        file.writeText("not json")
        val profiles = FlowProfiles(directory)
        assertTrue(profiles.running().isDefault)
        assertEquals(1, profiles.load().profiles.size)
    }
}
