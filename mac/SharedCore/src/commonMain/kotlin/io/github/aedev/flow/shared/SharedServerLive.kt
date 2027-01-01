package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.sync2.live.LiveChannel
import io.github.aedev.flow.sync2.live.LiveDevices
import io.github.aedev.flow.sync2.live.LiveTransport
import io.github.aedev.flow.sync2.store.MAX_LIVE_MESSAGE
import io.github.aedev.flow.sync2.store.StoreException
import io.ktor.client.plugins.websocket.DefaultClientWebSocketSession
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import io.ktor.websocket.readBytes
import io.ktor.websocket.readText
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Waits this long after a `changed` frame, so a burst of stored objects leads to one sync. */
private const val DEBOUNCE_MS = 3_000L
private const val FIRST_RETRY_MS = 5_000L
private const val LAST_RETRY_MS = 5 * 60_000L

/**
 * The Mac's twin of Android's LinkedLive: keeps the server's live socket open while the app listens, carries
 * live messages on it, and calls [changed] soon after another device stores something (spec/live.md, Server relay).
 */
internal class SharedServerLive(
    private val connect: suspend () -> DefaultClientWebSocketSession,
    private val channel: LiveChannel,
    private val devices: LiveDevices,
    private val scope: CoroutineScope,
    private val changed: suspend () -> Unit,
) {
    @Serializable
    private class ServerFrame(
        val type: String,
        val online: List<String> = emptyList(),
    )

    private var running: Job? = null

    fun start() {
        if (running?.isActive == true) return
        running = scope.launch { stayConnected() }
    }

    fun stop() {
        running?.cancel()
        running = null
    }

    private suspend fun stayConnected() {
        var retry = FIRST_RETRY_MS
        var closedAt = 0L
        while (true) {
            var opened = false
            try {
                val socket = connect()
                opened = true
                // What was stored while the socket was closed sent no frame.
                listen(socket, missed = closedAt > 0 && System.currentTimeMillis() - closedAt > DEBOUNCE_MS)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // A device the server no longer signs in has left the group: the next sync says so.
                if (e is StoreException.SignInRefused) return
                platformLog("Live channel unavailable: ${e.message}")
            }
            if (opened) closedAt = System.currentTimeMillis()
            retry = if (opened) FIRST_RETRY_MS else (retry * 2).coerceAtMost(LAST_RETRY_MS)
            delay(retry)
        }
    }

    /** One connection, until it closes. */
    private suspend fun listen(
        socket: DefaultClientWebSocketSession,
        missed: Boolean,
    ) = coroutineScope {
        val stored = Channel<Unit>(Channel.CONFLATED)
        if (missed) stored.trySend(Unit)
        val syncing =
            launch {
                for (ignored in stored) {
                    delay(DEBOUNCE_MS)
                    stored.tryReceive()
                    try {
                        changed()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        platformLog("Sync after a server change failed: ${e.message}")
                    }
                }
            }
        var detach: (() -> Unit)? = null
        try {
            detach =
                channel.attach(
                    object : LiveTransport {
                        override suspend fun send(envelope: ByteArray) = socket.send(Frame.Binary(true, envelope))
                    },
                )
            for (frame in socket.incoming) {
                // Checked here, as not every engine takes a frame limit (spec/store.md, Untrusted input).
                if (frame.data.size > MAX_LIVE_MESSAGE) break
                when (frame) {
                    is Frame.Binary -> channel.receive(frame.readBytes())
                    is Frame.Text -> {
                        val notice = serverFrame(frame.readText())
                        when (notice?.type) {
                            "changed" -> stored.trySend(Unit)
                            "peers" -> devices.serverPeers(notice.online.toSet())
                        }
                    }
                    else -> Unit
                }
            }
        } finally {
            syncing.cancel()
            detach?.invoke()
            devices.serverPeers(emptySet())
            withContext(NonCancellable) { runCatching { socket.close() } }
        }
    }

    private fun serverFrame(text: String): ServerFrame? =
        runCatching { frames.decodeFromString(ServerFrame.serializer(), text) }.getOrNull()

    private companion object {
        val frames = Json { ignoreUnknownKeys = true }
    }
}
