package io.github.aedev.flow.shared

import io.ktor.client.HttpClient
import io.ktor.client.plugins.timeout
import io.ktor.client.plugins.websocket.DefaultClientWebSocketSession
import io.ktor.client.plugins.websocket.webSocketSession
import io.ktor.client.request.header
import io.ktor.client.request.url

// The shapes Android's ServerStore takes from OkHttp, on ktor (see StoreTransport.kt).

internal typealias HttpUrl = DavUrl
internal typealias RequestBody = DavBody

internal fun String.toHttpUrlOrNull(): HttpUrl? = toDavUrlOrNull()

internal fun String.toMediaType(): String = this

internal class Request(
    val method: String,
    val url: HttpUrl,
    val headers: Map<String, String>,
    val body: RequestBody?,
) {
    class Builder {
        private var method = "GET"
        private var url: HttpUrl? = null
        private var body: RequestBody? = null
        private val headers = LinkedHashMap<String, String>()

        fun url(url: HttpUrl) = apply { this.url = url }

        fun header(
            name: String,
            value: String,
        ) = apply { headers[name] = value }

        fun method(
            method: String,
            body: RequestBody?,
        ) = apply {
            this.method = method
            this.body = body
        }

        fun post(body: RequestBody) = method("POST", body)

        fun put(body: RequestBody) = method("PUT", body)

        fun build() = Request(method, checkNotNull(url), headers, body)
    }
}

internal class ResponseBody(
    private val content: ByteArray,
) {
    fun bytes() = content

    fun string() = content.decodeToString()
}

/** An answer already read whole, so there is nothing to close. */
internal class Response(
    val code: Int,
    val body: ResponseBody,
) : AutoCloseable {
    val isSuccessful: Boolean get() = code in 200..299

    override fun close() = Unit
}

/** The server's live socket at [url], signed in through its subprotocol (spec/live.md, Server relay). */
internal suspend fun HttpClient.liveSocket(
    url: HttpUrl,
    protocol: String,
): DefaultClientWebSocketSession {
    val address = (if (url.isHttps) "wss" else "ws") + url.toString().substring(url.toString().indexOf("://"))
    return webSocketSession {
        url(address)
        header("Sec-WebSocket-Protocol", protocol)
        // It stays open as long as the app listens.
        timeout { requestTimeoutMillis = Long.MAX_VALUE; socketTimeoutMillis = Long.MAX_VALUE }
    }
}
