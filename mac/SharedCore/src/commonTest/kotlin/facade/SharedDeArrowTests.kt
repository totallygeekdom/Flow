package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.repository.DeArrowRepository
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SharedDeArrowTests {
    private val frame = "https://i.ytimg.com/vi/abc/hq2.jpg"

    private fun video(duration: Int = 100, isShort: Boolean = false) = Video(
        id = "abc", title = "", channelName = "", channelId = "", thumbnailUrl = "https://own",
        duration = duration, viewCount = 0, uploadDate = "", isShort = isShort,
    )

    private fun card(body: String?, randomFrame: Boolean = true, thumbnailsOnly: Boolean = false, video: Video = video()) =
        FlowDeArrow.show(video, body?.let(DeArrowRepository::parse), body != null, randomFrame, thumbnailsOnly, false)

    @Test
    fun communityTitleAndFrame() {
        val shown = card(
            """{"titles":[{"title":"Plain >Title","votes":3}],"thumbnails":[{"timestamp":12.5,"votes":0}]}""",
        )
        assertEquals("Plain Title", shown.title)
        assertEquals("https://dearrow-thumb.ajay.app/api/v1/getThumbnail?videoID=abc&time=12.5", shown.imageUrl)
        assertEquals(frame, shown.fallbackUrl)
        assertTrue(shown.isDeArrowImage)
    }

    @Test
    fun noSubmissionShowsTheRandomFrameUnlessSwitchedOff() {
        val body = """{"randomTime":0.5,"videoDuration":10}"""
        assertEquals("https://dearrow-thumb.ajay.app/api/v1/getThumbnail?videoID=abc&time=5.0", card(body).imageUrl)
        assertEquals("https://own", card(body, randomFrame = false).imageUrl)
        assertTrue(card(body, randomFrame = false, thumbnailsOnly = true).isDeArrowImage)
    }

    @Test
    fun thumbnailsOnlyNeverShowsTheUploaders() {
        assertNull(card(null, thumbnailsOnly = true).imageUrl)
        assertEquals(frame, card("{}", thumbnailsOnly = true).imageUrl)
        assertEquals("https://own", card("{}", thumbnailsOnly = true, video = video(isShort = true)).imageUrl)
    }
}
