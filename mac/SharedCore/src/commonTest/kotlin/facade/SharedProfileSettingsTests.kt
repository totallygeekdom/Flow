package facade

import io.github.aedev.flow.shared.FlowProfiles
import io.github.aedev.flow.shared.KeyValueStore
import io.github.aedev.flow.shared.SettingsScope
import kotlin.random.Random
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedProfileSettingsTests {
    // On the Mac this is a real preferences file, so it gets its own name and is removed afterwards.
    private val suite = "io.github.aedev.flow.test.profile-${Random.nextInt(0, Int.MAX_VALUE)}"

    @AfterTest
    fun backToTheDefaultProfile() {
        SettingsScope.use(null, emptySet())
        KeyValueStore.removeSuite(suite)
        listOf("dailyLimitMinutes", "stream_client").forEach { KeyValueStore.set(it, null) }
    }

    @Test
    fun anotherProfileHasItsOwnSettingsButSharesTheDeviceOnes() {
        KeyValueStore.set("dailyLimitMinutes", 15L)
        KeyValueStore.set("stream_client", "a")

        FlowProfiles("build/tmp/profile-settings").useSettings(suite, setOf("stream_client"))
        assertEquals(0L, KeyValueStore.long("dailyLimitMinutes"))
        assertEquals("a", KeyValueStore.string("stream_client"))
        KeyValueStore.set("dailyLimitMinutes", 30L)

        SettingsScope.use(null, emptySet())
        assertEquals(15L, KeyValueStore.long("dailyLimitMinutes"))
    }
}
