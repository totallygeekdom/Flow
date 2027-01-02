package io.github.aedev.flow.player.dlna

import io.github.aedev.flow.shared.compat.ConcurrentHashMap
import io.github.aedev.flow.shared.compat.Log
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.head
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsBytes
import io.ktor.http.HttpHeaders
import io.ktor.http.isSuccess
import io.ktor.network.selector.SelectorManager
import io.ktor.network.sockets.InetSocketAddress
import io.ktor.network.sockets.ServerSocket
import io.ktor.network.sockets.Socket
import io.ktor.network.sockets.aSocket
import io.ktor.network.sockets.openReadChannel
import io.ktor.network.sockets.openWriteChannel
import io.ktor.utils.io.ByteReadChannel
import io.ktor.utils.io.ByteWriteChannel
import io.ktor.utils.io.readLine
import io.ktor.utils.io.writeFully
import io.ktor.utils.io.writeStringUtf8
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.cancellation.CancellationException
import kotlin.random.Random

/**
 * Twin of Android's StreamProxyServer: the small HTTP server a renderer fetches a cast from, since
 * YouTube's links only answer the device that asked for them.
 *
 * Unlike Android's, a stream is read from YouTube [CHUNK] bytes at a time: URLSession keeps
 * whatever a slow reader hasn't taken yet in memory, and a whole film doesn't belong there.
 */
internal class CastProxy(
    private val http: HttpClient,
    /** Every interface for a renderer on the network; 127.0.0.1 for a player on this Mac. */
    private val bindHost: String = "0.0.0.0",
) {
    private class StreamEntry(
        val realUrl: String,
        val contentType: String,
        val contentLength: Long,
        val headers: Map<String, String>,
    )

    private val streams = ConcurrentHashMap<String, StreamEntry>()
    private val hlsPlaylists = ConcurrentHashMap<String, String>()

    private val lock = Mutex()
    private var scope: CoroutineScope? = null
    private var selector: SelectorManager? = null
    private var server: ServerSocket? = null
    private var port = 0

    val isRunning: Boolean get() = server != null

    suspend fun start() =
        lock.withLock {
            if (server != null) return@withLock
            val selector = SelectorManager(Dispatchers.IO)
            val bound =
                try {
                    aSocket(selector).tcp().bind(bindHost, 0)
                } catch (e: Exception) {
                    Log.e(TAG, "Proxy server error: ${e.message}")
                    selector.close()
                    return@withLock
                }
            val running = CoroutineScope(Dispatchers.IO + SupervisorJob())
            this.selector = selector
            scope = running
            port = (bound.localAddress as InetSocketAddress).port
            server = bound
            Log.i(TAG, "Proxy started on port $port")
            running.launch {
                while (isActive) {
                    val client =
                        try {
                            bound.accept()
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            Log.w(TAG, "Accept ended: ${e.message}")
                            break
                        }
                    launch { handleClient(client) }
                }
            }
        }

    /** Stops the server and forgets every registered stream. */
    fun stop() {
        scope?.cancel()
        scope = null
        runCatching { server?.close() }
        server = null
        runCatching { selector?.close() }
        selector = null
        streams.clear()
        hlsPlaylists.clear()
    }

    /** Registers [realUrl] and returns the address a renderer on [host]'s network fetches it at. */
    suspend fun registerStream(
        realUrl: String,
        host: String,
        contentType: String,
        headers: Map<String, String> = emptyMap(),
    ): String {
        check(isRunning) { "Proxy not running" }
        val path = "/s/${newId()}.${CastPlaylists.segmentFileExtension(contentType)}"
        streams[path] = StreamEntry(realUrl, contentType, probeContentLength(realUrl, headers), headers)
        return "http://$host:$port$path"
    }

    /**
     * Registers one video quality and the sound, and returns the HLS master playlist's address.
     * With [audioSegmentRanges] the playlists are cut into the files' own segments.
     */
    suspend fun registerHlsCast(
        host: String,
        videoVariants: List<CastStreamVariant>,
        audioUrl: String,
        audioMime: String,
        audioBitrate: Int,
        audioCodec: String,
        audioSegmentRanges: CastSegmentRanges?,
        durationSeconds: Long,
        headers: Map<String, String> = emptyMap(),
    ): String {
        check(isRunning && videoVariants.isNotEmpty()) { "Proxy not running or no variants" }
        val sessionId = newId()
        val durationSec = if (durationSeconds > 0) durationSeconds else 7200
        val targetDuration = durationSec + 1

        suspend fun playlist(
            proxyUrl: String,
            realUrl: String,
            contentType: String,
            ranges: CastSegmentRanges?,
        ): String =
            ranges?.let { segmentedPlaylist(proxyUrl, realUrl, contentType, it, headers) }
                ?: CastPlaylists.buildMediaPlaylist(proxyUrl, durationSec, targetDuration)

        val proxyAudioUrl = registerStream(audioUrl, host, audioMime, headers)
        val audioMediaPath = "/h/audio_$sessionId.m3u8"
        hlsPlaylists[audioMediaPath] = playlist(proxyAudioUrl, audioUrl, audioMime, audioSegmentRanges)

        val entries =
            videoVariants.mapIndexed { index, variant ->
                val proxyVideoUrl = registerStream(variant.url, host, variant.mime, headers)
                val videoMediaPath = "/h/v${variant.height}p_${sessionId}_$index.m3u8"
                hlsPlaylists[videoMediaPath] = playlist(proxyVideoUrl, variant.url, variant.mime, variant.segmentRanges)
                Triple("http://$host:$port$videoMediaPath", variant, proxyVideoUrl)
            }

        val masterPath = "/h/master_$sessionId.m3u8"
        hlsPlaylists[masterPath] =
            CastPlaylists.buildMasterPlaylist(
                variantEntries = entries,
                audioMediaUrl = "http://$host:$port$audioMediaPath",
                audioBitrate = audioBitrate,
                audioCodec = audioCodec,
            )
        return "http://$host:$port$masterPath"
    }

    /** Throws when the segment index can't be read, so a segmented cast fails instead of fetching the whole file. */
    private suspend fun segmentedPlaylist(
        proxyUrl: String,
        realUrl: String,
        contentType: String,
        ranges: CastSegmentRanges,
        headers: Map<String, String>,
    ): String {
        val bytes = fetch(realUrl, headers, ranges.index).second
        val index = CastSidx.parse(bytes, ranges.index.first) ?: error("No segment index in $contentType stream")
        return CastPlaylists.segmentedMediaPlaylist(proxyUrl, ranges.init, index)
    }

    private suspend fun fetch(
        url: String,
        headers: Map<String, String>,
        range: LongRange,
    ): Pair<Int, ByteArray> {
        val response =
            http.get(url) {
                headers.forEach { (name, value) -> header(name, value) }
                header(HttpHeaders.Range, "bytes=${range.first}-${range.last}")
            }
        check(response.status.isSuccess()) { "Upstream answered ${response.status.value}" }
        return response.status.value to response.bodyAsBytes()
    }

    private suspend fun probeContentLength(
        url: String,
        headers: Map<String, String>,
    ): Long =
        try {
            val response = http.head(url) { headers.forEach { (name, value) -> header(name, value) } }
            response.headers[HttpHeaders.ContentLength]?.toLongOrNull()?.takeIf { response.status.isSuccess() } ?: -1
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            -1
        }

    private suspend fun handleClient(socket: Socket) {
        try {
            val input = socket.openReadChannel()
            val output = socket.openWriteChannel(autoFlush = false)
            val request = withTimeoutOrNull(REQUEST_TIMEOUT_MS) { readRequest(input) } ?: return
            answer(output, request.first, request.second)
            output.flush()
            output.flushAndClose()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // A renderer that seeks or stops just hangs up.
            Log.d(TAG, "Client handler ended: ${e.message}")
        } finally {
            runCatching { socket.close() }
        }
    }

    /** The request line and the headers, by lowercase name. */
    private suspend fun readRequest(input: ByteReadChannel): Pair<String, Map<String, String>>? {
        val requestLine = input.readLine() ?: return null
        val headers = mutableMapOf<String, String>()
        while (true) {
            val line = input.readLine()
            if (line.isNullOrEmpty()) break
            val colon = line.indexOf(':')
            if (colon > 0) headers[line.substring(0, colon).trim().lowercase()] = line.substring(colon + 1).trim()
        }
        return requestLine to headers
    }

    private suspend fun answer(
        output: ByteWriteChannel,
        requestLine: String,
        headers: Map<String, String>,
    ) {
        val parts = requestLine.split(" ")
        if (parts.size < 2) return output.writeError(400, "Bad Request")
        val method = parts[0].uppercase()
        // Renderers may append their own query parameters; the proxy keys purely on the path.
        val path = parts[1].substringBefore('?')

        val playlist = if (path.startsWith("/h/")) hlsPlaylists[path] else null
        val stream = streams[path]
        if (playlist == null && stream == null) return output.writeError(404, "Not Found")
        if (method != "GET" && method != "HEAD") return output.writeError(405, "Method Not Allowed")

        if (playlist != null) {
            val bytes = playlist.encodeToByteArray()
            output.writeHead(
                "200 OK",
                "Content-Type" to "application/vnd.apple.mpegurl",
                "Content-Length" to "${bytes.size}",
                "Access-Control-Allow-Origin" to "*",
            )
            if (method == "GET") output.writeFully(bytes)
            return
        }

        val entry = stream ?: return
        if (method == "HEAD") {
            val length = entry.contentLength.takeIf { it > 0 }?.let { "Content-Length" to "$it" }
            output.writeHead(
                "200 OK",
                "Content-Type" to entry.contentType,
                length,
                "Accept-Ranges" to "bytes",
                "Access-Control-Allow-Origin" to "*",
            )
            return
        }
        relay(output, entry, headers["range"])
    }

    private suspend fun relay(
        output: ByteWriteChannel,
        entry: StreamEntry,
        rangeHeader: String?,
    ) {
        val total = entry.contentLength
        // With no length to cut into pieces (a live playlist), the answer is passed on in one go.
        if (total <= 0) {
            val response =
                http.get(entry.realUrl) {
                    entry.headers.forEach { (name, value) -> header(name, value) }
                    rangeHeader?.let { header(HttpHeaders.Range, it) }
                }
            if (!response.status.isSuccess()) return output.writeError(response.status.value, "Upstream Error")
            val bytes = response.bodyAsBytes()
            output.writeHead(
                if (response.status.value == 206) "206 Partial Content" else "200 OK",
                "Content-Type" to (response.headers[HttpHeaders.ContentType] ?: entry.contentType),
                response.headers[HttpHeaders.ContentRange]?.let { "Content-Range" to it },
                "Content-Length" to "${bytes.size}",
                "Access-Control-Allow-Origin" to "*",
            )
            output.writeFully(bytes)
            return
        }

        val range = requestedRange(rangeHeader, total) ?: return output.writeError(416, "Range Not Satisfiable")
        var next = range.first
        var started = false
        while (next <= range.last) {
            val wanted = next..minOf(next + CHUNK - 1, range.last)
            val (status, bytes) =
                try {
                    fetch(entry.realUrl, entry.headers, wanted)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.e(TAG, "GET handler error: ${e.message}")
                    if (!started) output.writeError(502, "Upstream Error")
                    return
                }
            // Anything but the piece asked for would shift every byte after it.
            if (status != 206 || bytes.size.toLong() != wanted.last - wanted.first + 1) {
                if (!started) output.writeError(502, "Upstream Error")
                return
            }
            if (!started) {
                output.writeHead(
                    if (rangeHeader != null) "206 Partial Content" else "200 OK",
                    "Content-Type" to entry.contentType,
                    if (rangeHeader != null) "Content-Range" to "bytes ${range.first}-${range.last}/$total" else null,
                    "Content-Length" to "${range.last - range.first + 1}",
                    "Accept-Ranges" to "bytes",
                    "Access-Control-Allow-Origin" to "*",
                    "transferMode.dlna.org" to "Streaming",
                    "contentFeatures.dlna.org" to "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000",
                )
                started = true
            }
            output.writeFully(bytes)
            output.flush()
            next = wanted.last + 1
        }
    }

    private suspend fun ByteWriteChannel.writeHead(
        status: String,
        vararg headers: Pair<String, String>?,
    ) {
        writeStringUtf8(
            buildString {
                append("HTTP/1.1 $status\r\n")
                headers.filterNotNull().forEach { (name, value) -> append("$name: $value\r\n") }
                append("Connection: close\r\n\r\n")
            },
        )
    }

    private suspend fun ByteWriteChannel.writeError(
        code: Int,
        message: String,
    ) = writeHead("$code $message", "Content-Length" to "0")

    private fun newId(): String = Random.nextLong().toULong().toString(16).padStart(16, '0')

    companion object {
        private const val TAG = "StreamProxy"
        private const val REQUEST_TIMEOUT_MS = 30_000L
        const val CHUNK = 2L * 1024 * 1024

        /** The bytes a `Range` header asks for, all of them without one, or null when there are none. */
        fun requestedRange(
            header: String?,
            total: Long,
        ): LongRange? {
            val match = header?.let { Regex("""bytes=(\d*)-(\d*)""").find(it) } ?: return 0..total - 1
            val (from, to) = match.destructured
            val range =
                if (from.isEmpty()) {
                    val suffix = to.toLongOrNull() ?: return 0..total - 1
                    maxOf(total - suffix, 0)..total - 1
                } else {
                    (from.toLongOrNull() ?: return null)..minOf(to.toLongOrNull() ?: (total - 1), total - 1)
                }
            return range.takeIf { it.first <= it.last && it.first < total }
        }
    }
}
