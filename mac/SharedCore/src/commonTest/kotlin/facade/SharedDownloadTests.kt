package facade

import io.github.aedev.flow.innertube.models.response.PlayerResponse.StreamingData.Format
import io.github.aedev.flow.shared.SharedDownloadOptions
import io.github.aedev.flow.shared.SharedDownloadQueue
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedDownloadTests {
    @Test
    fun startsWaitingDownloadsUpToTheLimit() {
        val start =
            SharedDownloadQueue.toStart(
                ids = listOf("a", "b", "c", "d"),
                states = listOf("DOWNLOADING", "PAUSED", "PENDING", "PENDING"),
                running = setOf("a"),
                limit = 2,
                held = emptySet(),
            )
        assertEquals(listOf("c"), start)
    }

    private fun picture(itag: Int, height: Int, codecs: String, container: String = "mp4") =
        """{"itag":$itag,"url":"https://example.invalid/$itag","mimeType":"video/$container; codecs=\"$codecs\"",
            "bitrate":1,"width":${height * 16 / 9},"height":$height,"fps":30,"qualityLabel":"${height}p","quality":"hd"}"""

    private val options =
        SharedDownloadOptions(
            Json { explicitNulls = false }.decodeFromString<List<Format>>(
                listOf(
                    picture(315, 2160, "vp09.00.51.08", "webm"),
                    picture(401, 2160, "av01.0.13M.08"),
                    picture(299, 1080, "avc1.64002A"),
                    picture(399, 1080, "av01.0.09M.08"),
                ).joinToString(",", "[", "]"),
            ),
        )

    @Test
    fun aMacThatPlaysAv1GetsItAboveH264() {
        assertEquals(listOf(401, 299), options.videos(av1 = true, preferredCodec = null).map { it.itag })
        assertEquals(listOf(401, 399), options.videos(av1 = true, preferredCodec = "av1").map { it.itag })
        assertEquals(listOf(401, 299, 399), options.videoFormats(av1 = true).map { it.itag })
        assertEquals(emptyList(), options.unsaveable(av1 = true).map { it.itag })
    }

    @Test
    fun aMacWithoutAv1SaysWhatItCannotSave() {
        assertEquals(listOf(299), options.videos(av1 = false, preferredCodec = "av1").map { it.itag })
        assertEquals(listOf(401), options.unsaveable(av1 = false).map { it.itag })
    }
}
