package io.github.aedev.flow.innertube

import io.github.aedev.flow.innertube.models.normalizeYouTubeHostLanguage
import io.github.aedev.flow.innertube.pages.YouTubeCountParser
import io.github.aedev.flow.innertube.utils.sha1
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** Checks that the Mac twins behave like the Android files they replace. */
class TwinTests {
    @Test
    fun sha1MatchesKnownDigests() {
        assertEquals("a9993e364706816aba3e25717850c26c9cd0d89d", sha1("abc"))
        assertEquals("da39a3ee5e6b4b0d3255bfef95601890afd80709", sha1(""))
        assertEquals("84983e441c3bd26ebaae4aa1f95129e5e54670f1", sha1("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"))
    }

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
