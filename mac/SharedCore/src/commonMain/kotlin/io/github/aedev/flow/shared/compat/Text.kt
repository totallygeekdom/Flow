// Stand-ins for java.util.Base64, java.net.URLDecoder/URLEncoder, java.util.Locale and android.util.Log.
@file:OptIn(kotlin.io.encoding.ExperimentalEncodingApi::class)

package io.github.aedev.flow.shared.compat

import io.github.aedev.flow.shared.platformCountry
import io.github.aedev.flow.shared.platformLanguageName
import io.github.aedev.flow.shared.platformLanguageTag
import kotlin.io.encoding.Base64 as KotlinBase64

object Base64 {
    class Decoder internal constructor(private val codec: KotlinBase64) {
        fun decode(text: String): ByteArray = codec.decode(text.filterNot { it == '\n' || it == '\r' })

        fun decode(bytes: ByteArray): ByteArray = decode(bytes.decodeToString())
    }

    class Encoder internal constructor(private val codec: KotlinBase64) {
        fun encodeToString(bytes: ByteArray): String = codec.encode(bytes)

        fun encode(bytes: ByteArray): ByteArray = codec.encodeToByteArray(bytes)

        fun withoutPadding(): Encoder = Encoder(codec.withPadding(KotlinBase64.PaddingOption.ABSENT))
    }

    // Java's decoders accept input with or without padding.
    fun getDecoder() = Decoder(KotlinBase64.Default.withPadding(KotlinBase64.PaddingOption.PRESENT_OPTIONAL))

    fun getUrlDecoder() = Decoder(KotlinBase64.UrlSafe.withPadding(KotlinBase64.PaddingOption.PRESENT_OPTIONAL))

    fun getMimeDecoder() = Decoder(KotlinBase64.Mime.withPadding(KotlinBase64.PaddingOption.PRESENT_OPTIONAL))

    fun getEncoder() = Encoder(KotlinBase64.Default)

    fun getUrlEncoder() = Encoder(KotlinBase64.UrlSafe)
}

object URLDecoder {
    fun decode(text: String, charset: Charset): String = decode(text)

    fun decode(text: String, charset: String): String = decode(text)

    fun decode(text: String): String {
        val bytes = ArrayList<Byte>(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i]
            when {
                c == '+' -> { bytes.add(' '.code.toByte()); i++ }
                c == '%' && i + 2 < text.length -> {
                    bytes.add(text.substring(i + 1, i + 3).toInt(16).toByte()); i += 3
                }
                else -> { c.toString().encodeToByteArray().forEach(bytes::add); i++ }
            }
        }
        return bytes.toByteArray().decodeToString()
    }
}

object URLEncoder {
    fun encode(text: String, charset: Charset): String = encode(text)

    fun encode(text: String, charset: String): String = encode(text)

    /** application/x-www-form-urlencoded, as java.net.URLEncoder writes it. */
    fun encode(text: String): String = buildString {
        for (byte in text.encodeToByteArray()) {
            val c = (byte.toInt() and 0xff).toChar()
            when {
                c.isLetterOrDigit() && c.code < 128 || c in ".-*_" -> append(c)
                c == ' ' -> append('+')
                else -> append('%').append((byte.toInt() and 0xff).toString(16).uppercase().padStart(2, '0'))
            }
        }
    }
}

class Locale(val language: String, val country: String = "", val script: String = "") {
    fun toLanguageTag(): String = listOf(language.ifEmpty { "und" }, script, country).filter { it.isNotEmpty() }.joinToString("-")

    override fun toString(): String = listOf(language, country).filter { it.isNotEmpty() }.joinToString("_")

    /** The language's name in the system's language, or "" when unknown. */
    val displayLanguage: String get() = platformLanguageName(language)
    val displayName: String get() = if (country.isEmpty()) displayLanguage else "$displayLanguage ($country)"

    override fun equals(other: Any?): Boolean =
        other is Locale && other.language == language && other.country == country && other.script == script

    override fun hashCode(): Int = toLanguageTag().hashCode()

    companion object {
        val ROOT = Locale("")
        val US = Locale("en", "US")
        val ENGLISH = Locale("en")

        fun getDefault(): Locale {
            val parts = forLanguageTag(platformLanguageTag())
            return Locale(parts.language, parts.country.ifEmpty { platformCountry() }, parts.script)
        }

        fun forLanguageTag(tag: String): Locale {
            val parts = tag.replace('_', '-').split('-').filter { it.isNotEmpty() }
            val language = parts.firstOrNull()?.takeIf { it.length in 2..8 && it.all(Char::isLetter) }?.lowercase() ?: ""
            var script = ""
            var country = ""
            for (part in parts.drop(1)) {
                when {
                    script.isEmpty() && country.isEmpty() && part.length == 4 && part.all(Char::isLetter) ->
                        script = part.lowercase().replaceFirstChar(Char::uppercase)
                    country.isEmpty() && part.length == 2 && part.all(Char::isLetter) -> country = part.uppercase()
                    country.isEmpty() && part.length == 3 && part.all(Char::isDigit) -> country = part
                    else -> break
                }
            }
            return Locale(language, country, script)
        }
    }
}

/** Locale-independent, like Locale.ROOT; good enough for the tags and keys the YouTube code lowercases. */
fun String.lowercase(locale: Locale): String = lowercase()

fun String.uppercase(locale: Locale): String = uppercase()

// Only Kotlin calls this. Exported to Objective-C, its DEBUG constant collides
// with the DEBUG=1 macro Xcode defines in Debug builds and the header won't compile.
@OptIn(kotlin.experimental.ExperimentalObjCRefinement::class)
@kotlin.native.HiddenFromObjC
object Log {
    fun v(tag: String?, message: String?, error: Throwable? = null): Int = 0

    fun d(tag: String?, message: String?, error: Throwable? = null): Int = 0

    fun i(tag: String?, message: String?, error: Throwable? = null): Int = 0

    fun w(tag: String?, message: String?, error: Throwable? = null): Int = write("W", tag, message, error)

    fun w(tag: String?, error: Throwable?): Int = write("W", tag, null, error)

    fun e(tag: String?, message: String?, error: Throwable? = null): Int = write("E", tag, message, error)

    fun isLoggable(tag: String?, level: Int): Boolean = level >= WARN

    const val VERBOSE = 2
    const val DEBUG = 3
    const val INFO = 4
    const val WARN = 5
    const val ERROR = 6

    private const val KEPT_LINES = 400
    private val recent = ArrayDeque<String>()

    /** The last warnings and errors, for "Copy logs". */
    fun recentLines(): List<String> = synchronized(recent) { recent.toList() }

    private fun write(level: String, tag: String?, message: String?, error: Throwable?): Int {
        val line = "$level/$tag: ${message.orEmpty()}${error?.let { " ($it)" }.orEmpty()}"
        // The system log gets the whole trace; "Copy logs" keeps one line each.
        println("$level/$tag: ${message.orEmpty()}${error?.let { "\n${it.stackTraceToString()}" }.orEmpty()}")
        synchronized(recent) {
            recent.addLast(line)
            while (recent.size > KEPT_LINES) recent.removeFirst()
        }
        return 0
    }
}
