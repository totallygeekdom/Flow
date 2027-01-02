package io.github.aedev.flow.innertube

import io.github.aedev.flow.innertube.models.normalizeYouTubeHostLanguage
import io.github.aedev.flow.innertube.pages.YouTubeCountParser
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** Checks that the Mac twins behave like the Android files they replace. */
class TwinTests {
    @Test
    fun countsParseExactAndAbbreviated() {
        assertEquals(1_234_567L, YouTubeCountParser.parse("1,234,567 views", "en"))
        assertEquals(2_400_000L, YouTubeCountParser.parse("2.4M views", "en"))
        assertEquals(2_400_000L, YouTubeCountParser.parse("2,4 M de visualizaciones", "es"))
        assertEquals(334_000L, YouTubeCountParser.parse("334 K visualizaciones", "es"))
        assertEquals(1_013_511L, YouTubeCountParser.parse("1.013.511 visualizaciones", "es"))
        assertEquals(22_000L, YouTubeCountParser.parse("22K", null))
        assertNull(YouTubeCountParser.parse("No views", "en"))
    }

    @Test
    fun hostLanguageNormalizes() {
        assertEquals("zh-TW", normalizeYouTubeHostLanguage("zh-Hant"))
        assertEquals("zh-HK", normalizeYouTubeHostLanguage("zh_HK"))
        assertEquals("zh-CN", normalizeYouTubeHostLanguage("zh"))
        assertEquals("pt-BR", normalizeYouTubeHostLanguage("pt_BR"))
        assertEquals("pt", normalizeYouTubeHostLanguage("pt-PT"))
        assertEquals("de", normalizeYouTubeHostLanguage("system", fallbackLanguageTag = "de-DE"))
        assertEquals("en", normalizeYouTubeHostLanguage("kab"))
        assertEquals("fr", normalizeYouTubeHostLanguage(" fr-CA "))
    }
}
