// Mac twin of app/src/main/java/io/github/aedev/flow/innertube/pages/CompactNumberSuffixes.kt.
// Android reads compact-number suffixes from ICU; the Mac has no ICU API here, so it knows no
// per-language table yet and YouTubeCountParser falls back to English K/M/B.
package io.github.aedev.flow.innertube.pages

/** The suffixes a host language abbreviates counts with ("M", "Mio.", "万", "लाख"), each to its multiplier. */
internal fun interface CompactSuffixSource {
    /** Lowercased suffix to multiplier for [hl]; empty when the language is unknown. */
    fun suffixes(hl: String): Map<String, Long>
}

internal object IcuCompactSuffixSource : CompactSuffixSource {
    override fun suffixes(hl: String): Map<String, Long> = emptyMap()
}

private const val BIDI_MARKS = "‎‏؜"
private const val SPACE_CHARS = "            　 "

/**
 * Plain spaces for the no-break and thin ones number formats use, ASCII digits for every script's,
 * and no direction marks.
 */
internal fun normalizeCountText(raw: String): String =
    buildString(raw.length) {
        for (char in raw) {
            when {
                char in BIDI_MARKS -> Unit
                char.isDigit() -> append('0' + char.digitToInt())
                char in SPACE_CHARS || char.isWhitespace() -> append(' ')
                else -> append(char)
            }
        }
    }
