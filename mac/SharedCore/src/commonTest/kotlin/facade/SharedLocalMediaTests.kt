package facade

import io.github.aedev.flow.shared.FlowLocalMedia
import io.github.aedev.flow.shared.SharedLocalChoice
import io.github.aedev.flow.shared.SharedLocalFile
import io.github.aedev.flow.shared.SharedLocalPlayed
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedLocalMediaTests {
    private fun file(id: Long, title: String, folder: String, minutes: Long, added: Long) =
        SharedLocalFile(id, title, "$title.mp4", minutes * 60_000, 1_000, added, 1920, 1080, folder, folder, "")

    private val files = listOf(
        file(1, "Café tram", "Trips", 2, 10),
        file(2, "Lecture", "School", 40, 30),
        file(3, "Beach", "Trips", 10, 20),
    )

    private fun choice(query: String = "", length: String = "ANY", open: String? = null, hidden: List<String> = emptyList()) =
        SharedLocalChoice(query, "DATE_ADDED", length, "ANY", false, false, false, open, hidden)

    @Test
    fun filtersSortsAndGroupsAsAndroidDoes() {
        val all = FlowLocalMedia.state(files, choice(), listOf(SharedLocalPlayed("local_3", 0.5f, 5)), 1_000_000_000_000)
        assertEquals(listOf(2L, 3L, 1L), all.items)
        assertEquals(listOf("School", "Trips"), all.folders.map { it.id })
        assertEquals(listOf(3L), all.continueWatching)
        assertEquals(listOf(1L), FlowLocalMedia.state(files, choice(query = "cafe"), emptyList(), 0).items)
        assertEquals(listOf(3L), FlowLocalMedia.state(files, choice(length = "MEDIUM"), emptyList(), 0).items)
        assertEquals(listOf(3L, 1L), FlowLocalMedia.state(files, choice(open = "Trips"), emptyList(), 0).items)
        val hidden = FlowLocalMedia.state(files, choice(hidden = listOf("Trips")), emptyList(), 0)
        assertEquals(listOf(2L), hidden.items)
        assertEquals(2, hidden.hiddenCount)
    }
}
