package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.models.response.PlayerResponse
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json

class SharedCaptionTests {
    private val json = Json { ignoreUnknownKeys = true }

    private fun player() =
        sharedPlayer(
            json.decodeFromString<PlayerResponse>(
                """{"playabilityStatus":{"status":"OK","reason":null},"responseContext":{"visitorData":null,"serviceTrackingParams":null},"playerConfig":null,"streamingData":null,"videoDetails":null,"playbackTracking":null,"captions":{"playerCaptionsTracklistRenderer":{
                "captionTracks":[
                {"baseUrl":"https://t?v=1","languageCode":"en","kind":"asr","isTranslatable":true},
                {"baseUrl":"https://t?v=2","languageCode":"de"}],
                "translationLanguages":[{"languageCode":"es"}]}}}""",
            ),
        )

    @Test
    fun tracksAreAndroids() {
        val set = FlowCaptions.tracks(player(), "es", autoEnable = true, turnedOff = false, vtt = false)
        assertEquals(listOf("en", "de", "es"), set.tracks.map { it.languageTag })
        assertEquals("https://t?v=1&fmt=vtt", set.tracks[0].url)
        assertEquals("https://t?v=2&fmt=srv3", set.tracks[1].url)
        assertTrue(set.tracks[2].isTranslated)
        assertEquals(set.tracks[2].url, set.automaticUrl)
        assertNull(FlowCaptions.tracks(player(), "none", autoEnable = false, turnedOff = false, vtt = false).automaticUrl)
    }

    @Test
    fun speechCaptionsShowOneNewLineAtATime() {
        val vtt = "WEBVTT\n\n00:00:00.000 --> 00:00:02.000 align:start\n \nhello<00:00:00.500><c> there</c>\n\n" +
            "00:00:02.000 --> 00:00:02.010\nhello there\n \n\n" +
            "00:00:02.010 --> 00:00:04.000\nhello there\nsecond<c> line</c>\n"
        val lines = FlowCaptions.lines(vtt, true)
        assertEquals(listOf("hello there", "second line"), lines.map { it.text })
        assertEquals(listOf(0L, 2010L), lines.map { it.startMs })
        assertEquals(
            "1\n00:00:00,000 --> 00:00:02,010\nhello there\n\n2\n00:00:02,010 --> 00:00:04,000\nsecond line\n",
            FlowCaptions.srt(vtt, true),
        )
    }

    @Test
    fun authoredLinesKeepTheirBreaks() {
        val srt = "1\n00:00:01,000 --> 00:00:03,000\none &amp; two\nthree\n"
        assertEquals(listOf("one & two\nthree"), FlowCaptions.lines(srt, false).map { it.text })
    }
}
