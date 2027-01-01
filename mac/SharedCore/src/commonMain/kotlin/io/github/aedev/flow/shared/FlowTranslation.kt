package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.URLBuilder
import io.ktor.http.URLProtocol
import io.ktor.http.appendPathSegments
import io.ktor.http.contentType
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlin.coroutines.cancellation.CancellationException

/** The server's answer: [text] is null when it couldn't translate. */
class SharedTranslation(val text: String?, val host: String)

/**
 * Android's TranslationServer and TextTranslator (data/translation), for the viewer's own
 * LibreTranslate or Lingva server. Settings have Android's keys. Without a server the Mac offers
 * Apple's translation popover where Android opens a translator app. Mirror upstream changes here.
 */
object FlowTranslation {
    private const val LINGVA_CHUNK_BYTES = 2_000
    private const val LONG_LINE_CHARS = 500

    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** Whether Translate has a server to send text to. */
    fun usesServer(): Boolean = KeyValueStore.boolean("translation_use_server") && serverUrl() != null

    private fun serverUrl(): String? = normalizeUrl(KeyValueStore.string("translation_server_url").orEmpty())

    /** Null when Translate isn't set to a server. */
    @Throws(CancellationException::class)
    suspend fun translate(text: String): SharedTranslation? {
        if (!usesServer()) return null
        val base = serverUrl() ?: return null
        val host = URLBuilder(base).host
        val lingva = KeyValueStore.string("translation_server_type") == "lingva"
        val target = targetCode(KeyValueStore.string("translation_target")?.ifBlank { null } ?: YouTube.locale.hl, lingva)
        val translated =
            try {
                if (lingva) {
                    lingvaChunks(text).map { chunk ->
                        val url = URLBuilder(base).appendPathSegments("api", "v1", "auto", target)
                        url.appendPathSegments(listOf(chunk), encodeSlash = true)
                        val response = client.get(url.build())
                        parse(response.bodyAsText(), "translation").takeIf { response.status.value in 200..299 }
                    }.takeIf { parts -> parts.all { it != null } }?.joinToString("\n")
                } else {
                    val response =
                        client.post(URLBuilder(base).appendPathSegments("translate").build()) {
                            contentType(ContentType.Application.Json)
                            setBody(
                                buildJsonObject {
                                    put("q", text)
                                    put("source", "auto")
                                    put("target", target)
                                    put("format", "text")
                                    KeyValueStore.string("translation_api_key")?.ifBlank { null }?.let { put("api_key", it) }
                                }.toString(),
                            )
                        }
                    parse(response.bodyAsText(), "translatedText").takeIf { response.status.value in 200..299 }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
        return SharedTranslation(translated, host)
    }

    private fun parse(body: String, key: String): String? =
        runCatching { Json.parseToJsonElement(body).jsonObject[key]?.jsonPrimitive?.content }.getOrNull()

    /**
     * The address with a trailing slash, or null when it isn't one Flow sends text to: https, or
     * plain http only to this computer or the local network. No scheme means https.
     */
    fun normalizeUrl(input: String): String? {
        val trimmed = input.trim()
        if (trimmed.isEmpty() || trimmed.any { it.isWhitespace() } || '?' in trimmed || '#' in trimmed || '@' in trimmed) return null
        val withScheme = if ("://" in trimmed) trimmed else "https://$trimmed"
        val url = runCatching { URLBuilder(withScheme) }.getOrNull() ?: return null
        if (url.host.isEmpty() || (url.protocol != URLProtocol.HTTPS && url.protocol != URLProtocol.HTTP)) return null
        if (url.protocol == URLProtocol.HTTP && !isLocalHost(url.host)) return null
        val text = url.buildString()
        return if (text.endsWith("/")) text else "$text/"
    }

    internal fun isLocalHost(host: String): Boolean {
        val name = host.lowercase().trim('[', ']')
        val singleLabel = '.' !in name && ':' !in name
        if (name == "localhost" || singleLabel || listOf(".local", ".lan", ".home.arpa", ".internal").any(name::endsWith)) return true
        if (':' in name) return name == "::1" || name.startsWith("fc") || name.startsWith("fd") || name.startsWith("fe80:")
        val parts = name.split('.').map { it.toIntOrNull() ?: return false }
        if (parts.size != 4) return false
        val (a, b) = parts
        return when (a) {
            10, 127 -> true
            192 -> b == 168
            172 -> b in 16..31
            169 -> b == 254
            100 -> b in 64..127
            else -> false
        }
    }

    /** The server's code for a language tag from Settings. */
    internal fun targetCode(tag: String, lingva: Boolean): String {
        val parts = tag.replace('_', '-').split('-')
        val language = parts.first().lowercase()
        val traditional =
            language == "zh" && parts.drop(1).any { it.uppercase() == "TW" || it.uppercase() == "HK" || it.uppercase() == "HANT" }
        return when {
            traditional -> if (lingva) "zh_HANT" else "zt"
            language == "he" || language == "iw" -> if (lingva) "iw" else "he"
            language == "fil" -> "tl"
            language == "nb" || language == "no" -> if (lingva) "no" else "nb"
            else -> language
        }
    }

    /** Whole lines where they fit, since a Lingva request carries its text in the address. */
    internal fun lingvaChunks(text: String): List<String> {
        val chunks = mutableListOf<String>()
        val current = StringBuilder()
        var bytes = 0
        text.lines().flatMap { if (it.isEmpty()) listOf(it) else it.chunked(LONG_LINE_CHARS) }.forEach { line ->
            val size = line.encodeToByteArray().size
            if (current.isNotEmpty() && bytes + 1 + size > LINGVA_CHUNK_BYTES) {
                chunks += current.toString()
                current.clear()
                bytes = 0
            }
            if (current.isNotEmpty()) {
                current.append('\n')
                bytes++
            }
            current.append(line)
            bytes += size
        }
        if (current.isNotBlank()) chunks += current.toString()
        return chunks
    }
}
