package subscriptions

import io.github.aedev.flow.shared.FlowSubscriptions
import io.github.aedev.flow.shared.SharedSubscription
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

class BackupGroupTests {
    @Test
    fun restoresBackupGroupsOverSameNamesAndUndoes() =
        runBlocking {
            FlowSubscriptions.restart(Files.createTempDirectory("flow-groups").toString())
            FlowSubscriptions.restoreGroups("""[{"name":"Tech","channelIds":"UCa","sortOrder":0}]""", replace = false)
            val before = FlowSubscriptions.groupsJson()

            FlowSubscriptions.restoreGroups(
                """[{"name":"Tech","channelIds":"UCb,UCc","sortOrder":1},{"name":"Food","sortOrder":0,"extra":true}]""",
                replace = false,
            )
            val merged = FlowSubscriptions.groupsJson()
            assertTrue(merged.indexOf("Food") < merged.indexOf("Tech"), merged)
            assertTrue("UCb,UCc" in merged && "UCa" !in merged, merged)

            FlowSubscriptions.restoreGroups(before, replace = true)
            assertEquals(before, FlowSubscriptions.groupsJson())
        }

    @Test
    fun writesNewPipeSubscriptionsAndCountsTheOnesItCannot() {
        val export =
            FlowSubscriptions.exportNewPipe(
                listOf(SharedSubscription("UC" + "a".repeat(22), "Amy", ""), SharedSubscription("local_1", "Nope", "")),
                "1.0",
                1,
            )
        assertEquals(1, export.skipped)
        assertTrue("\"service_id\":0" in export.json && "/channel/UCaaaa" in export.json, export.json)
    }
}
