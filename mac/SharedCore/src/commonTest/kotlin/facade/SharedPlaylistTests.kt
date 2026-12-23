package facade

import io.github.aedev.flow.shared.FlowPlaylist
import io.github.aedev.flow.shared.SharedPlaylistVideo
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SharedPlaylistTests {
    private fun video(id: String, seconds: Int, views: Long) =
        SharedPlaylistVideo(id, id, "c", "UC1", "", "", seconds, views, "")

    private val videos = listOf(video("aaaaaaaaaaa", 60, 5), video("bbbbbbbbbbb", 0, 9), video("ccccccccccc", 30, 1))

    private fun sorted(order: String) = FlowPlaylist.sortedIds(videos, order).map { it.first() }.joinToString("")

    @Test
    fun sortsAsAndroidDoes() {
        assertEquals("abc", sorted("manual"))
        assertEquals("cab", sorted("shortest"))
        assertEquals("acb", sorted("longest"))
        assertEquals("bac", sorted("most_popular"))
        assertEquals("cba", sorted("date_added_newest"))
    }

    @Test
    fun writesAndroidsFile() {
        val text = FlowPlaylist.fileText("My: list", videos, 1)
        assertTrue("aaaaaaaaaaa" in text && "\"name\": \"My: list\"" in text)
        assertEquals("My_ list.json", FlowPlaylist.fileName("My: list"))
    }
}
