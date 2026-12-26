package facade

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.paging.DefaultMusicVideoSearch
import io.github.aedev.flow.data.paging.SearchPageLoader
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.innertube.pages.search.SearchResultsPage
import io.github.aedev.flow.innertube.pages.search.SearchSection
import io.github.aedev.flow.shared.FlowSearch
import io.github.aedev.flow.shared.SharedSearchFilter
import io.github.aedev.flow.shared.SharedSearchSession
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class SharedSearchTests {
    private fun filter(type: String = "ALL", watch: String = "ANY", date: String = "ANY") =
        SharedSearchFilter(type, "ANY", date, "RELEVANCE", emptyList(), watch)

    private fun video(id: String, channel: String) =
        SearchSection.Result(
            FeedItem.VideoItem(
                Video(
                    id = id, title = id, channelName = channel, channelId = channel, thumbnailUrl = "",
                    duration = 60, viewCount = 1, uploadDate = "",
                ),
            ),
        )

    private fun session(filter: SharedSearchFilter, sent: MutableList<String?> = mutableListOf()) =
        SharedSearchSession(
            "q", filter, false, true, false, listOf("blocked"), listOf("seen"),
            SearchPageLoader { _, params, continuation ->
                sent += params
                SearchResultsPage(
                    sections = if (continuation == null) {
                        listOf(video("seen", "a"), video("new", "a"), video("hidden", "blocked"))
                    } else {
                        listOf(video("new", "a"), video("later", "a"))
                    },
                    continuation = if (continuation == null) "next" else null,
                )
            },
            DefaultMusicVideoSearch,
        )

    @Test
    fun dropsBlockedChannelsAndRepeats() = runTest {
        val session = session(filter())
        val first = session.page(null)
        assertEquals(listOf("seen", "new"), first.items.map { it.id })
        assertEquals(listOf("later"), session.page(first.continuation).items.map { it.id })
    }

    @Test
    fun watchedFilterReadsTheMacsHistory() = runTest {
        val sent = mutableListOf<String?>()
        val page = session(filter(watch = "WATCHED"), sent).page(null)
        assertEquals(listOf("seen"), page.items.map { it.id })
        // Watched is applied here, not by YouTube, so a thinned page reads on.
        assertEquals(2, sent.size)
    }

    @Test
    fun filtersBecomeParams() = runTest {
        val plain = mutableListOf<String?>()
        session(filter(), plain).page(null)
        val recent = mutableListOf<String?>()
        session(filter(date = "THIS_WEEK"), recent).page(null)
        assertNull(plain.single())
        assertNotNull(recent.single())
    }

    @Test
    fun historyKeepsOneEntryPerQueryNewestFirst() {
        var stored = FlowSearch.rememberSearch("", "World news", filter(), 50, 1_000)
        stored = FlowSearch.rememberSearch(stored, "cats", filter(type = "SHORTS"), 50, 2_000)
        stored = FlowSearch.rememberSearch(stored, "world news ", filter(), 50, 3_000)
        val all = FlowSearch.history(stored, "", false, 90, 4_000)
        assertEquals(listOf("world news ", "cats"), all.map { it.query })
        assertNull(all[0].filter)
        assertEquals("SHORTS", all[1].filter?.contentType)
        assertEquals(listOf("cats"), FlowSearch.history(stored, "ca", false, 90, 4_000).map { it.query })
        assertEquals("", FlowSearch.history(FlowSearch.removeSearch(stored, all[0].id), "world", false, 90, 4_000).joinToString { it.query })
    }
}
