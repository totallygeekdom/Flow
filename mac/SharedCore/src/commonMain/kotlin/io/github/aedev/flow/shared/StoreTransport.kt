package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.IOException
import io.github.aedev.flow.sync.qr.LocalNetworkAddress
import io.github.aedev.flow.sync2.store.StoreException
import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.request.header
import io.ktor.client.request.prepareRequest
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsChannel
import io.ktor.http.ContentType
import io.ktor.http.HttpMethod
import io.ktor.http.Url
import io.ktor.http.content.ByteArrayContent
import io.ktor.http.decodeURLPart
import io.ktor.utils.io.readRemaining
import kotlinx.coroutines.CancellationException
import kotlinx.io.readByteArray
import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi

// What Android's WebDavStore and ServerStore take from OkHttp, on ktor.

/** The most a response other than an object may hold, as in Android's Transport.kt (spec/store.md, Untrusted input). */
internal const val MAX_RESPONSE = 16L * 1024 * 1024

/** A request body and its content type. */
internal class DavBody(
    val bytes: ByteArray,
    val type: String,
)

internal fun ByteArray.toRequestBody(type: String) = DavBody(this, type)

internal fun String.toRequestBody(type: String) = DavBody(encodeToByteArray(), type)

internal object Credentials {
    /** The Basic header, in ISO-8859-1 as OkHttp sends it. */
    @OptIn(ExperimentalEncodingApi::class)
    fun basic(
        user: String,
        password: String,
    ): String {
        val text = "$user:$password"
        return "Basic " + Base64.encode(ByteArray(text.length) { (text[it].code.takeIf { code -> code < 256 } ?: '?'.code).toByte() })
    }
}

/** An absolute http or https address. */
internal class DavUrl private constructor(
    val origin: String,
    val host: String,
    val isHttps: Boolean,
    val encodedPath: String,
    private val query: String = "",
) {
    val pathSegments: List<String> get() = encodedPath.removePrefix("/").split('/').map { it.decodeURLPart() }

    /** [reference] as a link on this page: a whole address, a path from the root or one from this folder. */
    fun resolve(reference: String): DavUrl? {
        val query = reference.substringAfter('?', "")
        val path = reference.substringBefore('?')
        val found = resolvePath(path) ?: return null
        return if (query.isEmpty()) found else DavUrl(found.origin, found.host, found.isHttps, found.encodedPath, "?$query")
    }

    private fun resolvePath(reference: String): DavUrl? =
        when {
            "://" in reference -> reference.toDavUrlOrNull()
            reference.startsWith("/") -> (origin + reference).toDavUrlOrNull()
            else -> (origin + encodedPath.substringBeforeLast('/') + "/" + reference).toDavUrlOrNull()
        }

    override fun toString() = origin + encodedPath + query

    companion object {
        fun parse(text: String): DavUrl? {
            val scheme = text.substringBefore("://", "").lowercase()
            if (scheme != "http" && scheme != "https") return null
            val rest = text.substringAfter("://")
            val authority = rest.substringBefore('/')
            // A login in the address would be kept with the group, and a query or fragment has no place in a folder.
            if (authority.isEmpty() || '@' in authority || '?' in rest || '#' in rest) return null
            val url = runCatching { Url("$scheme://$authority/") }.getOrNull() ?: return null
            return DavUrl("$scheme://$authority", url.host.removeSurrounding("[", "]"), scheme == "https", encode("/" + rest.substringAfter('/', "")))
        }

        /** What a path may not hold as written, such as a space, percent-encoded; what is already encoded stays. */
        private fun encode(path: String): String =
            buildString {
                for (byte in path.encodeToByteArray()) {
                    val char = byte.toInt().toChar()
                    if (char.code in 0x21..0x7e && char !in "\"<>\\^`{|}") {
                        append(char)
                    } else {
                        append('%').append((byte.toInt() and 0xff).toString(16).uppercase().padStart(2, '0'))
                    }
                }
            }
    }
}

internal fun String.toDavUrlOrNull(): DavUrl? = DavUrl.parse(trim())

/**
 * The client for a folder at [base] (spec/store.md, Transport security): HTTPS anywhere, plain HTTP only to a
 * private address, and redirects refused. Android also allows HTTP to a `.local` name; the Mac doesn't.
 */
internal fun storeClient(base: DavUrl): HttpClient {
    if (!base.isHttps && !LocalNetworkAddress.isLocal(base.host)) throw StoreException.Insecure()
    return HttpClient(folderHttpEngine(direct = !base.isHttps)) {
        followRedirects = false
        install(WebSockets)
        expectSuccess = false
        install(HttpTimeout) {
            connectTimeoutMillis = 10_000
            socketTimeoutMillis = 30_000
            requestTimeoutMillis = 60_000
        }
    }
}

/** One request: the status and at most [limit] bytes of the answer. [failed] hears why nothing was answered. */
internal suspend fun davSend(
    client: HttpClient,
    method: String,
    url: DavUrl,
    body: DavBody?,
    headers: Map<String, String>,
    limit: Long,
    failed: (String) -> Unit,
): Pair<Int, ByteArray> =
    try {
        client
            .prepareRequest(url.toString()) {
                this.method = HttpMethod(method)
                headers.forEach { (name, value) -> header(name, value) }
                if (body != null) setBody(ByteArrayContent(body.bytes, ContentType.parse(body.type)))
            }.execute { response ->
                val bytes = response.bodyAsChannel().readRemaining(limit + 1).readByteArray()
                if (bytes.size > limit) throw StoreException.TooLarge()
                response.status.value to bytes
            }
    } catch (e: CancellationException) {
        throw e
    } catch (e: StoreException) {
        throw e
    } catch (e: Exception) {
        failed("${e::class.simpleName}: ${e.message}")
        throw StoreException.Network(IOException(e.message))
    }
