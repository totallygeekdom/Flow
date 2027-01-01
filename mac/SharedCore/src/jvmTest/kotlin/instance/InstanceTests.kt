package io.github.aedev.flow.player.stream.instance

import io.github.aedev.flow.data.local.VideoInstance
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class InstanceTests {
    private val base = InstanceBase("https://my.server/tube")

    @Test
    fun addressesAreReadAsAndroidReadsThem() {
        assertEquals("https://inv.example.com", VideoInstance.normalizeUrl(" inv.example.com/ "))
        assertEquals("http://192.168.1.5:3000", VideoInstance.normalizeUrl("HTTP://192.168.1.5:3000/watch?v=x"))
        assertEquals("https://host.example/sub", VideoInstance.normalizeUrl("https://user:pw@Host.example/sub/?a=1#b"))
        assertNull(VideoInstance.normalizeUrl("two words"))
        assertNull(VideoInstance.normalizeUrl("ftp://example.com"))
    }

    @Test
    fun streamsStayOnTheServer() {
        assertEquals(
            "https://my.server/tube/videoplayback?itag=1&host=r1.googlevideo.com",
            InstanceUrls.onInstance(base, "https://r1.googlevideo.com/videoplayback?itag=1"),
        )
        assertEquals("https://my.server/tube/a?b=%2C", InstanceUrls.onInstance(base, "/a?b=%2C"))
        assertNull(InstanceUrls.relayedOnly(base, "https://r1.googlevideo.com/videoplayback"))
        assertEquals("https://proxy.example/v?x=1", InstanceUrls.relayedOnly(base, "https://proxy.example/v?x=1"))
    }

    @Test
    fun anInvidiousAnswerBecomesStreams() {
        val body =
            """{"title":"T","lengthSeconds":19,"adaptiveFormats":[
            {"itag":137,"url":"https://r1.googlevideo.com/videoplayback?itag=137","type":"video/mp4; codecs=\"avc1.64\"",
             "size":"1920x1080","init":"0-740","index":"741-800","bitrate":"5","clen":"9"},
            {"itag":140,"url":"/videoplayback?itag=140&xtags=lang%3Den","type":"audio/mp4; codecs=\"mp4a\""}]}"""
        val json =
            Json {
                ignoreUnknownKeys = true
                isLenient = true
                coerceInputValues = true
                explicitNulls = false
            }
        val video = json.decodeFromString<InvidiousVideo>(body).toStreams("id", base)
        assertEquals(listOf(137, 140), video.formats.map { it.itag })
        assertEquals("0", video.playerResponse(0).streamingData?.adaptiveFormats?.first()?.initRange?.start)
    }
}
