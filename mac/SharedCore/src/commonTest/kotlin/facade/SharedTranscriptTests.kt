package io.github.aedev.flow.shared

import kotlin.test.Test
import kotlin.test.assertEquals

class SharedTranscriptTests {
    private val body =
        """{"events":[{"tStartMs":0,"dDurationMs":8000,"segs":[{"utf8":"hello there"}]},
           {"tStartMs":8000,"aAppend":1,"segs":[{"utf8":"hello"}]},
           {"tStartMs":9000,"dDurationMs":2000,"segs":[{"utf8":"second line"}]}]}"""

    @Test
    fun linesSitUnderTheirChapters() {
        val cues = FlowTranscript.parse(body)
        assertEquals(listOf("hello there", "second line"), cues.map { it.text })
        val chapters = listOf(SharedTranscriptChapter(0, "Start"), SharedTranscriptChapter(9000, "Later"))
        assertEquals(
            listOf("Start", "hello there", "Later", "second line"),
            FlowTranscript.rows(cues, chapters, "").map { it.text },
        )
        assertEquals(listOf("Later", "second line"), FlowTranscript.rows(cues, chapters, "SECOND").map { it.text })
        assertEquals("[0:00] hello there\n[0:09] second line", FlowTranscript.text(cues, emptyList(), true))
    }

    @Test
    fun theShownSubtitleIsReadFirst() {
        val tracks =
            listOf(
                SharedTranscriptTrack("https://a", "de", false, false),
                SharedTranscriptTrack("https://b", "en", true, false),
            )
        assertEquals("https://b", FlowTranscript.pickTrack(tracks, null, null, null, null, null))
        assertEquals("https://a", FlowTranscript.pickTrack(tracks, null, "https://a", "en", null, null))
    }
}
