package facade

import io.github.aedev.flow.shared.FlowHls
import io.github.aedev.flow.shared.HlsDecoders
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class SharedHlsTests {
    private val all = HlsDecoders(vp9 = true, av1 = true)

    private fun variant(size: String, name: String, codec: String = "avc1.64001f", bandwidth: Int = 100, fps: Int = 30) =
        "#EXT-X-STREAM-INF:BANDWIDTH=$bandwidth,CODECS=\"mp4a.40.2,$codec\",RESOLUTION=$size,FRAME-RATE=$fps,AUDIO=\"234\"\n" +
            "https://v.example/$name.m3u8"

    private fun master(vararg variants: String) =
        listOf(
            "#EXTM3U",
            "#EXT-X-INDEPENDENT-SEGMENTS",
            "#EXT-X-MEDIA:URI=\"https://v.example/sound.m3u8\",TYPE=AUDIO,GROUP-ID=\"234\",NAME=\"Default\"",
            *variants,
        ).joinToString("\n")

    private val ladder =
        master(variant("640x360", "360"), variant("1280x720", "720"), variant("1920x1080", "1080"), variant("3840x2160", "2160", "vp09.00.51.08"))

    @Test
    fun onlyTheChosenQualityIsLeft() {
        val pinned = assertNotNull(FlowHls.pin(ladder, 1080, live = false, all))
        assertEquals(1080, pinned.quality)
        assertContains(pinned.playlist, "https://v.example/1080.m3u8")
        assertContains(pinned.playlist, "https://v.example/sound.m3u8")
        assertFalse("360.m3u8" in pinned.playlist)
        assertFalse("720.m3u8" in pinned.playlist)
        assertFalse("2160.m3u8" in pinned.playlist)
    }

    @Test
    fun aMissingQualityTakesTheClosestForAVideoAndTheOneBelowForLive() {
        assertEquals(1080, FlowHls.pin(ladder, 1440, live = true, all)?.quality)
        assertEquals(2160, FlowHls.pin(ladder, 2160, live = false, all)?.quality)
        val two = master(variant("640x360", "360"), variant("1280x720", "720"))
        assertEquals(720, FlowHls.pin(two, 1080, live = false, all)?.quality)
        assertEquals(360, FlowHls.pin(two, 240, live = true, all)?.quality)
    }

    @Test
    fun portraitAndWidePicturesAreNamedLikeYouTube() {
        val tall = master(variant("360x640", "360"), variant("1080x1920", "1080"))
        assertEquals(1080, FlowHls.pin(tall, 720 + 200, live = false, all)?.quality)
        val wide = master(variant("1280x534", "720"), variant("1920x800", "1080"), variant("2560x1068", "1440"))
        val pinned = assertNotNull(FlowHls.pin(wide, 1080, live = false, all))
        assertContains(pinned.playlist, "https://v.example/1080.m3u8")
    }

    @Test
    fun h264ThenFrameRateThenBandwidthBreakATie() {
        val tied =
            master(
                variant("1920x1080", "vp9", "vp09.00.40.08", bandwidth = 900, fps = 60),
                variant("1920x1080", "slow", bandwidth = 800, fps = 30),
                variant("1920x1080", "small", bandwidth = 300, fps = 60),
                variant("1920x1080", "large", bandwidth = 500, fps = 60),
            )
        val pinned = assertNotNull(FlowHls.pin(tied, 1080, live = false, all))
        assertEquals(1, pinned.playlist.lines().count { it.startsWith("#EXT-X-STREAM-INF") })
        assertContains(pinned.playlist, "https://v.example/large.m3u8")
    }

    @Test
    fun aPlaylistItCannotServeIsLeftAlone() {
        assertNull(FlowHls.pin("#EXTM3U\n#EXT-X-STREAM-INF:RESOLUTION=640x360\nrelative.m3u8", 1080, live = false, all))
        assertNull(FlowHls.pin("#EXTM3U", 1080, live = false, all))
    }

    @Test
    fun theMenuListsOnlyWhatTheMacDecodes() {
        assertEquals(listOf(2160, 1080, 720, 360), FlowHls.qualities(ladder, all).map { it.quality })
        val h264Only = HlsDecoders(vp9 = false, av1 = false)
        assertEquals(listOf(1080, 720, 360), FlowHls.qualities(ladder, h264Only).map { it.quality })
        assertEquals(1080, FlowHls.pin(ladder, 2160, live = false, h264Only)?.quality)
    }
}
