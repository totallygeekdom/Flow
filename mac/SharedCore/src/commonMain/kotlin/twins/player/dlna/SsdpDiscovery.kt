package io.github.aedev.flow.player.dlna

import io.github.aedev.flow.shared.SsdpSocket
import io.github.aedev.flow.shared.compat.Log
import io.github.aedev.flow.shared.compat.StringReader
import io.github.aedev.flow.shared.compat.URI
import io.github.aedev.flow.shared.compat.XmlPullParser
import io.github.aedev.flow.shared.compat.XmlPullParserFactory
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.URLBuilder
import io.ktor.http.takeFrom
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.TimeSource

/**
 * Twin of Android's SsdpDiscovery: sends SSDP M-SEARCHes to 239.255.255.250:1900 from every local
 * network a renderer could be on, and fetches each answer's device description to find its
 * AVTransport control URL. The socket itself is per platform (SsdpSocket).
 */
internal class SsdpDiscovery(
    private val http: HttpClient,
    private val scope: CoroutineScope,
) {
    private val foundLock = Mutex()

    /** Searches for [DISCOVERY_TIMEOUT_MS] ms and hands every resolved renderer to [onResolved]. */
    suspend fun discover(onResolved: (DlnaDevice) -> Unit) {
        val sources = CastNetwork.discoveryInterfaces(CastNetwork.localAddresses())
        Log.i(TAG, "SSDP search on ${sources.joinToString { "${it.interfaceName}=${it.ip}" }.ifEmpty { "default route" }}")
        val found = mutableSetOf<String>()
        withTimeoutOrNull(DISCOVERY_TIMEOUT_MS + 1_000L) {
            coroutineScope {
                sources.ifEmpty { listOf(null) }.forEach { source ->
                    launch { searchFrom(source, found, onResolved) }
                }
            }
        }
    }

    private suspend fun searchFrom(
        source: LocalIpv4?,
        found: MutableSet<String>,
        onResolved: (DlnaDevice) -> Unit,
    ) {
        try {
            withContext(Dispatchers.IO) {
                val socket = SsdpSocket(source?.interfaceName, source?.ip)
                try {
                    receiveAnswers(socket, source, found, onResolved)
                } finally {
                    socket.close()
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.e(TAG, "SSDP discovery error on ${source?.interfaceName ?: "default route"}: ${e.message}")
        }
    }

    private suspend fun receiveAnswers(
        socket: SsdpSocket,
        source: LocalIpv4?,
        found: MutableSet<String>,
        onResolved: (DlnaDevice) -> Unit,
    ) {
        val start = TimeSource.Monotonic.markNow()
        var sent = 0
        while (start.elapsedNow() < DISCOVERY_TIMEOUT_MS.milliseconds) {
            currentCoroutineContext().ensureActive()
            // Resent because a single UDP packet is easily lost on a busy hotspot.
            if (sent < SEARCH_ROUNDS && start.elapsedNow() >= (sent * SEARCH_INTERVAL_MS).milliseconds) {
                SEARCH_TARGETS.forEach { target -> socket.send(mSearch(target), SSDP_ADDR, SSDP_PORT) }
                sent++
            }
            val raw = socket.receive(RECEIVE_POLL_MS)?.let(::parseSSDP)?.copy(localHost = source?.ip) ?: continue
            // A renderer answers every round and every search target, under one uuid.
            if (foundLock.withLock { found.add(raw.usn.substringBefore("::")) }) {
                scope.launch { resolveDevice(raw)?.let(onResolved) }
            }
        }
    }

    private fun mSearch(target: String): ByteArray =
        buildString {
            append("M-SEARCH * HTTP/1.1\r\n")
            append("HOST: $SSDP_ADDR:$SSDP_PORT\r\n")
            append("MAN: \"ssdp:discover\"\r\n")
            append("MX: 3\r\n")
            append("ST: $target\r\n")
            append("\r\n")
        }.encodeToByteArray()

    fun parseSSDP(response: String): DlnaDevice? {
        var location: String? = null
        var usn: String? = null
        for (line in response.lines()) {
            val lower = line.lowercase()
            when {
                lower.startsWith("location:") -> location = line.substringAfter(":").trim()
                lower.startsWith("usn:") -> usn = line.substringAfter(":").trim()
            }
        }
        if (location.isNullOrBlank()) return null
        return DlnaDevice(
            friendlyName = location,
            location = location,
            usn = usn ?: location,
        )
    }

    private suspend fun resolveDevice(device: DlnaDevice): DlnaDevice? =
        try {
            describe(device, http.get(device.location).bodyAsText())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.e(TAG, "resolveDevice failed for ${device.location}: ${e.message}")
            null
        }

    /** [device] with the name and control URL its description [xml] gives, or null when it can't play. */
    fun describe(
        device: DlnaDevice,
        xml: String,
    ): DlnaDevice? {
        var friendlyName = device.friendlyName
        var urlBaseFromXml: String? = null
        var avTransportControlPath: String? = null
        var inAVTransport = false
        var inServiceType = false
        var inControlUrl = false

        val parser = XmlPullParserFactory.newInstance().newPullParser()
        parser.setInput(StringReader(xml))

        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            when (event) {
                XmlPullParser.START_TAG -> {
                    when (parser.name?.lowercase()) {
                        "friendlyname" -> {
                            event = parser.next()
                            if (event == XmlPullParser.TEXT) friendlyName = parser.text.trim()
                        }

                        "urlbase" -> {
                            event = parser.next()
                            if (event == XmlPullParser.TEXT) urlBaseFromXml = parser.text.trim()
                        }

                        "servicetype" -> inServiceType = true

                        "controlurl" -> if (inAVTransport) inControlUrl = true
                    }
                }

                XmlPullParser.TEXT -> {
                    when {
                        inServiceType -> {
                            if (parser.text.lowercase().contains("avtransport")) inAVTransport = true
                            inServiceType = false
                        }

                        inControlUrl -> {
                            avTransportControlPath = parser.text.trim()
                            inControlUrl = false
                        }
                    }
                }

                XmlPullParser.END_TAG -> {
                    if (parser.name?.lowercase() == "service") inAVTransport = false
                }
            }
            event = parser.next()
        }

        val path = avTransportControlPath
        if (path == null) {
            Log.w(TAG, "No AVTransport service found at ${device.location}")
            return null
        }
        return device.copy(friendlyName = friendlyName, avTransportUrl = resolveControlUrl(device.location, urlBaseFromXml, path))
    }

    private fun resolveControlUrl(
        descriptionUrl: String,
        urlBase: String?,
        controlPath: String,
    ): String {
        if (controlPath.startsWith("http://") || controlPath.startsWith("https://")) {
            return controlPath
        }
        val base = if (!urlBase.isNullOrBlank()) urlBase else descriptionUrl
        // takeFrom resolves a relative path against what the builder already holds.
        return URLBuilder(base).takeFrom(controlPath).buildString()
    }

    private companion object {
        const val TAG = "DlnaCastManager"
        const val SSDP_ADDR = "239.255.255.250"
        const val SSDP_PORT = 1900
        const val DISCOVERY_TIMEOUT_MS = 5_000L
        const val RECEIVE_POLL_MS = 250
        const val SEARCH_ROUNDS = 3
        const val SEARCH_INTERVAL_MS = 1_000L

        // Some renderers answer only the device type, others only the service.
        val SEARCH_TARGETS =
            listOf(
                "urn:schemas-upnp-org:service:AVTransport:1",
                "urn:schemas-upnp-org:device:MediaRenderer:1",
            )
    }
}
