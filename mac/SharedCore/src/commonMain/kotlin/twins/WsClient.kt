package io.github.aedev.flow.sync.transport

import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.websocket.DefaultClientWebSocketSession
import io.ktor.client.plugins.websocket.WebSockets
import io.ktor.client.plugins.websocket.webSocketSession
import io.ktor.websocket.Frame
import io.ktor.websocket.readBytes
import kotlinx.coroutines.cancel

private const val QUEUED_MESSAGES = 4
private const val PING_INTERVAL_MS = 20_000L

/**
 * Twin of Android's WsClient, which runs on OkHttp. With a [maxMessage], a message over it fails the
 * connection and only a few wait to be received. No proxy and no redirects: these connections stay on
 * the local network.
 */
class WsClient(private val maxMessage: Long = Long.MAX_VALUE) {
    suspend fun connect(url: String): SyncConnection {
        val client =
            HttpClient(CIO) {
                followRedirects = false
                install(WebSockets) {
                    maxFrameSize = maxMessage
                    pingIntervalMillis = PING_INTERVAL_MS
                    if (maxMessage != Long.MAX_VALUE) channels { incoming = bounded(QUEUED_MESSAGES) }
                }
            }
        try {
            return KtorClientConnection(client, client.webSocketSession(url))
        } catch (e: Throwable) {
            client.close()
            throw e
        }
    }
}

private class KtorClientConnection(
    private val client: HttpClient,
    private val session: DefaultClientWebSocketSession,
) : SyncConnection {
    override suspend fun send(bytes: ByteArray) = session.send(Frame.Binary(true, bytes))

    override suspend fun receive(): ByteArray? {
        while (true) {
            val frame = session.incoming.receiveCatching().getOrNull() ?: return null
            if (frame is Frame.Binary) return frame.readBytes()
        }
    }

    override fun close() {
        session.cancel()
        client.close()
    }
}
