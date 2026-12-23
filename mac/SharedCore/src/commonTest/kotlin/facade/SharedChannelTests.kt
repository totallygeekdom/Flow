package facade

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.innertube.pages.channel.ChannelTabContent
import io.github.aedev.flow.innertube.pages.channel.ChannelTabKind
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.shared.SharedChannelTabSession
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedChannelTests {
    private fun video(id: String) =
        FeedItem.VideoItem(
            Video(
                id = id, title = id, channelName = "c", channelId = "UC1", thumbnailUrl = "",
                duration = 60, viewCount = 1, uploadDate = "today",
            ),
        )

    private fun session(watchState: String) =
        SharedChannelTabSession(
            "UC1", "c", "", "", "Videos", "p", null, watchState, listOf("seen"), false,
        ) { _, _ -> Result.success(ChannelTabContent(kind = ChannelTabKind.Videos, items = listOf(video("seen"), video("new"), video("new")))) }

    @Test
    fun theWatchedFilterAndDuplicatesAreAndroids() =
        runBlocking {
            assertEquals(listOf("seen", "new"), session("ANY").page(null).items.map { it.id })
            assertEquals(listOf("new"), session("UNWATCHED").page(null).items.map { it.id })
            assertEquals(listOf("seen"), session("WATCHED").page(null).items.map { it.id })
        }
}
