package home

import io.github.aedev.flow.shared.FlowHome
import io.github.aedev.flow.shared.SharedChannel
import io.github.aedev.flow.shared.SharedDatedVideo
import io.github.aedev.flow.shared.SharedHistoryEntry
import io.github.aedev.flow.shared.SharedHomeLibrary
import io.github.aedev.flow.shared.SharedHomeSettings
import io.github.aedev.flow.shared.SharedHomeState
import io.github.aedev.flow.shared.SharedVideo
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/** Runs Android's Home pipeline from stored uploads; no request needs to succeed. */
class FlowHomeTest {
    private fun video(n: Int) =
        SharedVideo(
            "video$n", "Upload number $n about woodworking", "Channel $n", "UC$n", "https://i.ytimg.com/vi/video$n/hq720.jpg",
            600, 1_000, "1 day ago", false, false, "",
        )

    @Test
    fun buildsHomeFromStoredUploadsAndHidesStartedOnes() =
        runBlocking {
            val now = System.currentTimeMillis()
            FlowHome.start(Files.createTempDirectory("home").toString())
            val library =
                SharedHomeLibrary(
                    subscriptions = (1..12).map { SharedChannel("UC$it", "Channel $it", "", 0) },
                    feed = (1..12).map { SharedDatedVideo(video(it), now - it * 3_600_000L) },
                    // Half watched: it belongs to Continue watching, not the feed.
                    history = listOf(SharedHistoryEntry(video(1), 300_000, 600_000, now)),
                    liked = emptyList(),
                    dislikedIds = emptyList(),
                    playlistVideos = emptyList(),
                    blockedChannelIds = listOf("UC2"),
                )
            FlowHome.update(library, SharedHomeSettings("US", true, true, false, "ALMOST_FINISHED", true, true, true))
            FlowHome.show()
            var state: SharedHomeState = FlowHome.nextState(0)
            withTimeout(120_000) {
                while (state.isLoading || state.cards.isEmpty()) state = FlowHome.nextState(state.version)
            }
            val ids = state.cards.map { it.video.id }
            // With the other lanes empty, only the followed lane's share of the page fills.
            assertTrue(ids.size >= 3, "cards: $ids")
            assertTrue("video1" !in ids && "video2" !in ids, "cards: $ids")
            assertEquals(listOf("video1"), state.continueWatchingIds)
            assertEquals("From a channel you follow", state.cards.first().why.lineSequence().first())

            // A chip loads only its own sources; with YouTube unreachable it has the stored uploads.
            assertEquals("All", state.chips.chips.first().label)
            assertTrue(state.chips.chips.any { it.key == "recent" })
            FlowHome.selectChip("recent")
            withTimeout(120_000) {
                while (state.chips.status == "all" || state.chips.status == "loading") state = FlowHome.nextState(state.version)
            }
            assertEquals("recent", state.chips.selected)
            assertEquals("videos", state.chips.status)
            assertTrue(state.chips.videos.none { it.id == "video1" || it.id == "video2" })

            FlowHome.update(library, SharedHomeSettings("US", true, true, false, "ALMOST_FINISHED", true, true, false))
            state = FlowHome.nextState(state.version)
            withTimeout(10_000) {
                while (state.chips.selected != "all" || state.chips.chips.size != 1) state = FlowHome.nextState(state.version)
            }
        }
}
