// Mac twin of app/src/main/java/io/github/aedev/flow/innertube/models/YouTubeLocale.kt.
// java.util.Locale's tag parsing is replaced by a small BCP 47 reader. Mirror upstream changes here.
package io.github.aedev.flow.innertube.models

import io.github.aedev.flow.shared.platformLanguageTag
import kotlinx.serialization.Serializable

@Serializable
data class YouTubeLocale(
    val gl: String, // geolocation
    val hl: String, // host language
) {
    companion object {
        val EXTRACTION = YouTubeLocale(gl = "US", hl = "en")
    }
}

internal fun normalizeYouTubeHostLanguage(
    languageTag: String,
    fallbackLanguageTag: String = platformLanguageTag(),
): String {
    val candidate = languageTag.trim()
        .takeUnless { it.isBlank() || it.equals("system", ignoreCase = true) }
        ?: fallbackLanguageTag
    val locale = LanguageTag.parse(candidate.replace('_', '-'))
    val language = locale.language
        .lowercase()
        .takeUnless { it.isBlank() || it == "und" }
        ?: "en"

    return when (language) {
        "kab" -> "en"
        "pt" -> if (locale.country.equals("BR", ignoreCase = true)) "pt-BR" else "pt"
        "zh" -> when {
            locale.country.equals("HK", ignoreCase = true) -> "zh-HK"
            locale.script.equals("Hant", ignoreCase = true) ||
                locale.country.equals("TW", ignoreCase = true) ||
                locale.country.equals("MO", ignoreCase = true) -> "zh-TW"
            else -> "zh-CN"
        }
        else -> language
    }
}

/** The parts of a BCP 47 tag ("zh-Hant-TW") that the language rules above read. */
internal data class LanguageTag(val language: String, val script: String, val country: String) {
    companion object {
        fun parse(tag: String): LanguageTag {
            val parts = tag.split('-').filter { it.isNotEmpty() }
            val language = parts.firstOrNull()?.takeIf { it.length in 2..8 && it.all(Char::isLetter) } ?: ""
            var script = ""
            var country = ""
            for (part in parts.drop(1)) {
                when {
                    script.isEmpty() && country.isEmpty() && part.length == 4 && part.all(Char::isLetter) -> script = part
                    country.isEmpty() && part.length == 2 && part.all(Char::isLetter) -> country = part.uppercase()
                    country.isEmpty() && part.length == 3 && part.all(Char::isDigit) -> country = part
                    else -> break
                }
            }
            return LanguageTag(language, script, country)
        }
    }
}
