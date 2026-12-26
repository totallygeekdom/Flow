package io.github.aedev.flow.player.dlna

import io.github.aedev.flow.shared.SharedPlayer
import io.github.aedev.flow.shared.SharedStream
import io.github.aedev.flow.shared.SsdpSocket
import io.github.aedev.flow.shared.castSources
import io.github.aedev.flow.shared.platformHttpEngine
import io.ktor.client.HttpClient
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.net.HttpURLConnection
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.nio.ByteBuffer
import java.util.Collections
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A tiny HTTP server: [answer] gets the request line, the headers and the body. */
private class FakeServer(answer: (String, Map<String, String>, String) -> Triple<String, Map<String, String>, ByteArray>) {
    private val server = ServerSocket(0)
    val url = "http://127.0.0.1:${server.localPort}"

    init {
        thread(isDaemon = true) {
            while (!server.isClosed) {
                val client: Socket = runCatching { server.accept() }.getOrNull() ?: break
                thread(isDaemon = true) {
                    client.use {
                        val input = it.getInputStream()
                        fun line(): String {
                            val text = StringBuilder()
                            while (true) {
                                val b = input.read()
                                if (b == -1 || b == '\n'.code) return text.toString().trimEnd('\r')
                                text.append(b.toChar())
                            }
                        }
                        val request = line()
                        val headers = mutableMapOf<String, String>()
                        while (true) {
                            val header = line().ifEmpty { break }
                            headers[header.substringBefore(':').lowercase()] = header.substringAfter(':').trim()
                        }
                        val body = input.readNBytes(headers["content-length"]?.toInt() ?: 0).decodeToString()
                        val (status, out, bytes) = answer(request, headers, body)
                        val head = StringBuilder("HTTP/1.1 $status\r\n")
                        (mapOf("Content-Length" to "${bytes.size}") + out).forEach { (k, v) -> head.append("$k: $v\r\n") }
                        head.append("Connection: close\r\n\r\n")
                        it.getOutputStream().write(head.toString().toByteArray())
                        if (!request.startsWith("HEAD")) it.getOutputStream().write(bytes)
                        it.getOutputStream().flush()
                    }
                }
            }
        }
    }
}

/** A version 0 sidx with two segments of 100 and 50 bytes, 2 s and 1 s long. */
private fun sidx(): ByteArray =
    ByteBuffer.allocate(32 + 24).apply {
        putInt(56)
        put("sidx".toByteArray())
        putInt(0)
        putInt(1)
        putInt(1000)
        putInt(0)
        putInt(0)
        putShort(0)
        putShort(2)
        putInt(100); putInt(2000); putInt(0)
        putInt(50); putInt(1000); putInt(0)
    }.array()

/** A file whose index sits at 10..65, as an fMP4 stream's does. */
private val FILE = ByteArray(5_000_000) { (it % 251).toByte() }.also { sidx().copyInto(it, 10) }

private val upstreamAgents: MutableList<String?> = Collections.synchronizedList(mutableListOf())

private fun upstream() =
    FakeServer { request, headers, _ ->
        upstreamAgents += headers["user-agent"]
        val range = headers["range"]
        if (request.startsWith("HEAD") || range == null) {
            Triple("200 OK", mapOf("Content-Type" to "video/mp4"), FILE)
        } else {
            val (from, to) = range.removePrefix("bytes=").split('-').map { it.toInt() }
            Triple(
                "206 Partial Content",
                mapOf("Content-Type" to "video/mp4", "Content-Range" to "bytes $from-$to/${FILE.size}"),
                FILE.copyOfRange(from, to + 1),
            )
        }
    }

/** A renderer that says it plays once told to, unless the address has [refuses] in it. */
private class FakeRenderer(val refuses: String? = null) {
    val actions: MutableList<String> = Collections.synchronizedList(mutableListOf())
    val uris: MutableList<String> = Collections.synchronizedList(mutableListOf())

    @Volatile
    private var state = "STOPPED"
    private val server =
        FakeServer { _, headers, body ->
            val action = headers["soapaction"].orEmpty().substringAfter('#').trim('"')
            var answer = ""
            when (action) {
                "SetAVTransportURI" -> uris += body.substringAfter("<CurrentURI>").substringBefore("</CurrentURI>")
                "Play" -> state = if (refuses != null && refuses in uris.last()) "STOPPED" else "PLAYING"
                "Stop" -> state = "STOPPED"
                "GetTransportInfo" -> answer = "<CurrentTransportState>$state</CurrentTransportState>"
            }
            if (action != "GetTransportInfo") actions += action
            Triple("200 OK", emptyMap(), answer.toByteArray())
        }
    val device = DlnaDevice("TV", "${server.url}/desc.xml", "uuid:tv::urn:x", "${server.url}/control")
}

private fun stream(url: String, mime: String, height: Int, ranges: Boolean, label: String? = null) =
    SharedStream(
        itag = 1, url = url, mimeType = mime, bitrate = 1000, width = height * 16 / 9, height = height,
        qualityLabel = label, isDefaultAudioTrack = true,
        initStart = if (ranges) 0 else -1, initEnd = if (ranges) 9 else -1,
        indexStart = if (ranges) 10 else -1, indexEnd = if (ranges) 65 else -1,
    )

private fun sources(url: String, ranges: Boolean = true) =
    CastSources(
        h264 = listOf(CastStreamVariant(url, 1920, 1080, 1000, segmentRanges = if (ranges) CastSegmentRanges(0L..9L, 10L..65L) else null)),
        av1 = emptyList(),
        audioUrl = url,
        audioMime = "audio/mp4",
        audioBitrate = 128_000,
        audioCodec = "mp4a.40.2",
        audioSegmentRanges = if (ranges) CastSegmentRanges(0L..9L, 10L..65L) else null,
        muxedUrl = "$url?itag=18",
        durationSeconds = 3,
        headers = mapOf("User-Agent" to "agent/1"),
    )

private fun get(url: String, range: String? = null): Triple<Int, Map<String, String?>, ByteArray> {
    val connection = URL(url).openConnection() as HttpURLConnection
    range?.let { connection.setRequestProperty("Range", it) }
    val code = connection.responseCode
    val bytes = if (code < 400) connection.inputStream.readBytes() else ByteArray(0)
    return Triple(code, mapOf("range" to connection.getHeaderField("Content-Range")), bytes)
}

private suspend fun until(condition: () -> Boolean) = withTimeout(20_000) { while (!condition()) delay(50) }

class CastTest {
    private fun manager() = DlnaCastManager(HttpClient(platformHttpEngine()), startTimeoutMs = 1_500, hostFor = { "127.0.0.1" })

    @Test
    fun aRendererGetsSegmentedPlaylistsAndTheFileThroughTheMac() =
        runBlocking {
            val youtube = upstream()
            val tv = FakeRenderer()
            val manager = manager()
            assertTrue(manager.cast(tv.device, "A <video>", sources("${youtube.url}/file")))
            until { manager.currentDevice.value != null }
            assertEquals(listOf("Stop", "SetAVTransportURI", "Play"), tv.actions.toList())

            val master = get(tv.uris.single()).third.decodeToString()
            assertTrue("RESOLUTION=1920x1080" in master && "TYPE=AUDIO" in master, master)
            val video = get(master.trim().lines().last()).third.decodeToString()
            assertTrue("#EXT-X-MAP:URI=" in video && "BYTERANGE=\"10@0\"" in video, video)
            // The index ends at byte 66, where the first segment starts.
            assertTrue("#EXT-X-BYTERANGE:100@66" in video && "#EXT-X-BYTERANGE:50@166" in video, video)
            assertTrue("#EXTINF:2.000," in video && "#EXTINF:1.000," in video, video)

            val proxied = video.trim().lines().first { it.startsWith("http") }
            val whole = get(proxied)
            assertEquals(200, whole.first)
            assertContentEquals(FILE, whole.third)
            val part = get(proxied, "bytes=3000000-4999999")
            assertEquals(206, part.first)
            assertEquals("bytes 3000000-4999999/5000000", part.second["range"])
            assertContentEquals(FILE.copyOfRange(3_000_000, 5_000_000), part.third)
            assertEquals(416, get(proxied, "bytes=9000000-").first)
            assertEquals(404, get(proxied.substringBefore("/s/") + "/s/nothing.mp4").first)
            assertTrue(upstreamAgents.all { it == "agent/1" }, "$upstreamAgents")

            manager.disconnect()
            assertNull(manager.currentDevice.value)
            until { tv.actions.count { it == "Stop" } == 2 }
        }

    @Test
    fun aRendererThatCantPlayOneWayIsOfferedTheNextAndRemembered() =
        runBlocking {
            val youtube = upstream()
            // Never starts a master playlist: only the single file at the end of the ladder.
            val tv = FakeRenderer(refuses = "/h/master")
            val manager = manager()
            manager.cast(tv.device, "Video", sources("${youtube.url}/file"))
            // Segmented fails; a whole-file playlist isn't waited for, so it is taken as playing.
            until { tv.uris.size == 2 && manager.currentDevice.value != null }
            manager.cast(tv.device, "Video", sources("${youtube.url}/file"))
            until { tv.uris.size == 3 }
            val playlist = get(tv.uris.last()).third.decodeToString()
            val video = get(playlist.trim().lines().last()).third.decodeToString()
            assertTrue("#EXT-X-MAP" !in video, "The segmented way should be skipped: $video")
            manager.disconnect()
        }

    @Test
    fun nothingToSendIsSaidAtOnce() {
        val none = sources("x").copy(h264 = emptyList(), muxedUrl = null)
        assertTrue(!manager().cast(FakeRenderer().device, "Video", none))
    }

    @Test
    fun theStreamsAreTheOnesAndroidPicks() {
        val player =
            SharedPlayer(
                userAgent = "ua", refusal = null, videoId = "v", title = "t", channelName = "c", channelId = "i",
                lengthSeconds = 10, viewCount = 1, thumbnailUrl = null, description = "", isLive = false,
                hlsManifestUrl = null,
                muxedFormats = listOf(stream("muxed", "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", 360, false)),
                adaptiveFormats =
                    listOf(
                        stream("h720", "video/mp4; codecs=\"avc1.4d401f\"", 720, true, "720p"),
                        stream("h1080", "video/mp4; codecs=\"avc1.640028\"", 1080, true, "1080p"),
                        stream("av1-1080", "video/mp4; codecs=\"av01.0.08M.08\"", 1080, true, "1080p"),
                        stream("av1-2160", "video/mp4; codecs=\"av01.0.12M.08\"", 2160, true, "2160p"),
                        stream("vp9", "video/webm; codecs=\"vp9\"", 2160, true, "2160p"),
                    ),
            )
        player.allAudio =
            listOf(
                stream("opus", "audio/webm; codecs=\"opus\"", 0, true),
                stream("aac", "audio/mp4; codecs=\"mp4a.40.2\"", 0, true),
            )
        val picked = castSources(player)
        assertEquals("h1080", picked.h264.single().url)
        assertEquals("avc1.640028", picked.h264.single().codec)
        assertEquals("av1-2160", picked.av1.single().url)
        assertEquals("aac", picked.audioUrl)
        assertEquals(10L..65L, picked.audioSegmentRanges?.index)
        assertEquals("muxed", picked.muxedUrl)
        assertEquals("ua", picked.headers["User-Agent"])
    }

    @Test
    fun aDescriptionNamesTheRendererAndItsControlAddress() {
        val discovery = SsdpDiscovery(HttpClient(platformHttpEngine()), kotlinx.coroutines.GlobalScope)
        val raw = discovery.parseSSDP("HTTP/1.1 200 OK\r\nLOCATION: http://10.0.0.5:8008/dd/desc.xml\r\nUSN: uuid:1::x\r\n\r\n")!!
        val xml =
            """<?xml version="1.0"?><root><device><friendlyName>Lounge &amp; TV</friendlyName><serviceList>
            <service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/rc</controlURL></service>
            <service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>av/control</controlURL></service>
            </serviceList></device></root>"""
        val device = assertNotNull(discovery.describe(raw, xml))
        assertEquals("Lounge & TV", device.friendlyName)
        assertEquals("http://10.0.0.5:8008/dd/av/control", device.avTransportUrl)
    }

    @Test
    fun aSearchHearsItsAnswer() {
        val renderer = java.net.DatagramSocket(0, java.net.InetAddress.getByName("127.0.0.1"))
        thread(isDaemon = true) {
            val packet = java.net.DatagramPacket(ByteArray(2048), 2048)
            renderer.receive(packet)
            val answer = "HTTP/1.1 200 OK".toByteArray()
            renderer.send(java.net.DatagramPacket(answer, answer.size, packet.socketAddress))
        }
        val socket = SsdpSocket(null, null)
        socket.send("M-SEARCH".toByteArray(), "127.0.0.1", renderer.localPort)
        assertEquals("HTTP/1.1 200 OK", socket.receive(5_000))
        assertNull(socket.receive(100))
        socket.close()
    }
}
