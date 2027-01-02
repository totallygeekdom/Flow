package facade

import io.github.aedev.flow.shared.FlowProfiles
import io.github.aedev.flow.shared.KeyValueStore
import io.github.aedev.flow.shared.SettingsScope
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedProfileSettingsTests {
    @AfterTest
    fun backToTheDefaultProfile() {
        SettingsScope.use(null, emptySet())
        listOf("dailyLimitMinutes", "stream_client").forEach { KeyValueStore.set(it, null) }
    }

    @Test
    fun anotherProfileHasItsOwnSettingsButSharesTheDeviceOnes() {
        KeyValueStore.set("dailyLimitMinutes", 15L)
        KeyValueStore.set("stream_client", "a")

        FlowProfiles("build/tmp/profile-settings").useSettings("kids", setOf("stream_client"))
        assertEquals(0L, KeyValueStore.long("dailyLimitMinutes"))
        assertEquals("a", KeyValueStore.string("stream_client"))
        KeyValueStore.set("dailyLimitMinutes", 30L)

        SettingsScope.use(null, emptySet())
        assertEquals(15L, KeyValueStore.long("dailyLimitMinutes"))
    }
}
