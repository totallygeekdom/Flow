// Mac twin of app/src/main/java/io/github/aedev/flow/innertube/pages/YouTubeCountParser.kt.
// java.math and Unicode script lookups are replaced with plain Kotlin. Mirror upstream changes here.
package io.github.aedev.flow.innertube.pages


/**
 * Reads a count as YouTube renders it in the request's host language: an exact one
 * ("1.013.511 visualizaciones", "334 435 просмотров") or an abbreviated one ("2,4 M de
 * visualizaciones", "33万回視聴", "3.3 लाख व्यूज़"). The suffix is looked up in [hl]'s own table and
 * then as English K/M/B, which YouTube also uses in some languages ("334 K visualizaciones").
 */
internal object YouTubeCountParser {
    fun parse(
        text: String?,
        hl: String?,
        suffixSource: CompactSuffixSource = IcuCompactSuffixSource,
    ): Long? {
        val normalized = normalizeCountText(text ?: return null)
        val number = NUMBER.find(normalized) ?: return null
        val value = readNumber(number.value) ?: return null
        val rest = normalized.substring(number.range.last + 1).trimStart().lowercase()
        val multiplier =
            hl
                ?.takeIf(String::isNotBlank)
                ?.let { matchSuffix(rest, suffixSource.suffixes(it)) }
                ?: matchSuffix(rest, ENGLISH_SUFFIXES)
                ?: 1L
        return value.times(multiplier)
    }

    private val NUMBER = Regex("""[0-9](?:[0-9.,'’ ٫٬]*[0-9])?""")

    private val ENGLISH_SUFFIXES = mapOf("k" to 1_000L, "m" to 1_000_000L, "b" to 1_000_000_000L)

    // A grouping separator is always followed by three digits and a compact decimal never is, so the
    // text itself tells "2,4 M" from "334.435" without trusting the locale's symbols, which differ
    // from what YouTube prints in some languages (Arabic's U+066B against YouTube's ".").
    private fun readNumber(token: String): Decimal? {
        val lastSeparator = token.indexOfLast { !it.isDigit() }
        val digitsAfter = token.length - lastSeparator - 1
        val isDecimal = lastSeparator >= 0 && token[lastSeparator] in DECIMAL_MARKS && digitsAfter != 3
        val plain =
            if (isDecimal) {
                token.substring(0, lastSeparator).filter(Char::isDigit) + "." + token.substring(lastSeparator + 1)
            } else {
                token.filter(Char::isDigit)
            }
        return Decimal.parse(plain)
    }

    private fun matchSuffix(
        rest: String,
        suffixes: Map<String, Long>,
    ): Long? =
        suffixes.entries
            .filter { (suffix, _) -> rest.startsWith(suffix) && endsWord(rest, suffix) }
            .maxByOrNull { (suffix, _) -> suffix.length }
            ?.value

    // Han and Hangul suffixes run straight into the next word ("33万回視聴", "33만회"); alphabetic
    // ones must end where a word does, or "mil" would read as English "m".
    private fun endsWord(
        rest: String,
        suffix: String,
    ): Boolean {
        val next = rest.getOrNull(suffix.length) ?: return true
        val last = suffix.last()
        val joinsNext =
            isUnspacedScript(last) ||
                !last.isLetter()
        return joinsNext || !next.isLetter()
    }

    // Han and Hangul, as the JVM's Unicode script data would classify them (BMP ranges).
    private fun isUnspacedScript(char: Char): Boolean =
        char in '\u2E80'..'\u2FDF' || char == '\u3005' || char == '\u3007' || char in '\u3021'..'\u3029' ||
            char in '\u3038'..'\u303B' || char in '\u3400'..'\u4DBF' || char in '\u4E00'..'\u9FFF' ||
            char in '\uF900'..'\uFAFF' || char in '\u1100'..'\u11FF' || char in '\u3131'..'\u318E' ||
            char in '\uA960'..'\uA97F' || char in '\uAC00'..'\uD7FF' || char in '\uFFA0'..'\uFFDC'

    /** An exact decimal ("2.4") in plain Kotlin: its digits and how many sit after the point. */
    private class Decimal(val digits: Long, val scale: Int) {
        /** The value times [multiplier], cut to a whole number like the Android version; null on overflow. */
        fun times(multiplier: Long): Long? {
            if (scale > 18) return null
            var divisor = 1L
            repeat(scale) { divisor *= 10 }
            val whole = digits / divisor
            val fraction = digits % divisor
            if (multiplier != 0L && whole > Long.MAX_VALUE / multiplier) return null
            if (multiplier != 0L && fraction > Long.MAX_VALUE / multiplier) return null
            return whole * multiplier + fraction * multiplier / divisor
        }

        companion object {
            fun parse(text: String): Decimal? {
                val point = text.indexOf('.')
                val digits = text.replace(".", "")
                if (digits.isEmpty() || digits.length > 18 || !digits.all(Char::isDigit)) return null
                return Decimal(digits.toLong(), if (point < 0) 0 else text.length - point - 1)
            }
        }
    }

    private const val DECIMAL_MARKS = ".,٫"
}
