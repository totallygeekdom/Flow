package io.github.aedev.flow.player.dlna

import io.github.aedev.flow.shared.compat.ConcurrentHashMap
import io.github.aedev.flow.shared.compat.Log
import io.ktor.client.HttpClient
import io.ktor.http.Url
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.cancellation.CancellationException

/** The streams of one video that a cast is built from. */
internal data class CastSources(
    /** The best H.264 and the best AV1 quality, one of each at most: renderers fail mixed playlists. */
    val h264: List<CastStreamVariant>,
    val av1: List<CastStreamVariant>,
    val audioUrl: String?,
    val audioMime: String,
    val audioBitrate: Int,
    val audioCodec: String,
    val audioSegmentRanges: CastSegmentRanges?,
    /** A file with picture and sound together, or the live stream. */
    val muxedUrl: String?,
    val durationSeconds: Long,
    /** What the links must be fetched with. */
    val headers: Map<String, String> = emptyMap(),
)

/**
 * Twin of Android's DlnaCastManager, without its music casting. YouTube's links only answer the
 * device that asked for them, so the renderer is handed this Mac's [CastProxy] instead.
 */
internal class DlnaCastManager(
    private val http: HttpClient,
    private val startTimeoutMs: Long = SEGMENTED_START_TIMEOUT_MS,
    private val hostFor: ((DlnaDevice) -> String)? = null,
) {
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())

    private val _devices = MutableStateFlow<List<DlnaDevice>>(emptyList())
    val devices: StateFlow<List<DlnaDevice>> = _devices.asStateFlow()

    private val _currentDevice = MutableStateFlow<DlnaDevice?>(null)
    val currentDevice: StateFlow<DlnaDevice?> = _currentDevice.asStateFlow()

    private val _isDiscovering = MutableStateFlow(false)
    val isDiscovering: StateFlow<Boolean> = _isDiscovering.asStateFlow()

    private var discoveryJob: Job? = null
    private val discovery = SsdpDiscovery(http, scope)
    private val transport = DlnaTransport(http)
    private val proxy = CastProxy(http)

    private enum class CastMode { SEGMENTED_AV1, SEGMENTED, WHOLE_FILE, MUXED }

    // In memory only: the first cast to a renderer after an app start probes the ladder again.
    private val failedCastModes = ConcurrentHashMap<String, Set<CastMode>>()
    private var castJob: Job? = null

    /** Searches the network and lists each renderer once it is resolved. */
    fun startDiscovery() {
        discoveryJob?.cancel()
        _devices.value = emptyList()
        _isDiscovering.value = true
        discoveryJob =
            scope.launch {
                val job = coroutineContext[Job]
                try {
                    proxy.start()
                    discovery.discover(::addResolvedDevice)
                } finally {
                    // A newer search has taken over the flag.
                    if (discoveryJob === job) _isDiscovering.value = false
                }
            }
    }

    fun stopDiscovery() {
        discoveryJob?.cancel()
        discoveryJob = null
        _isDiscovering.value = false
    }

    private fun addResolvedDevice(resolved: DlnaDevice) {
        _devices.update { current ->
            val id = resolved.usn.substringBefore("::")
            if (current.any { it.usn.substringBefore("::") == id }) {
                current.map { if (it.usn.substringBefore("::") == id) resolved else it }
            } else {
                current + resolved
            }
        }
    }

    /**
     * Casts a video to [device], trying each way in turn and skipping those the renderer already
     * failed: AV1 goes above 1080p but most renderers can't decode it, segmented fMP4 HLS starts in
     * seconds but older renderers can't play it, single-segment HLS works there but downloads the
     * whole file first, and a file with picture and sound together is the last resort.
     *
     * @return false when the video has no stream a renderer can be sent, so nothing is cast.
     */
    fun cast(
        device: DlnaDevice,
        title: String,
        sources: CastSources,
    ): Boolean {
        val canHls = sources.h264.isNotEmpty() && sources.audioUrl != null
        val modes =
            listOfNotNull(
                CastMode.SEGMENTED_AV1.takeIf {
                    canHls && sources.av1.firstOrNull()?.segmentRanges != null && sources.audioSegmentRanges != null
                },
                CastMode.SEGMENTED.takeIf {
                    canHls && sources.h264.first().segmentRanges != null && sources.audioSegmentRanges != null
                },
                CastMode.WHOLE_FILE.takeIf { canHls },
                CastMode.MUXED.takeIf { sources.muxedUrl != null },
            )
        val deviceKey = device.usn.substringBefore("::")
        // A mode is skipped only once it failed on this renderer, never because a video lacked it.
        val ladder = (modes - failedCastModes[deviceKey].orEmpty()).ifEmpty { modes }
        if (ladder.isEmpty()) return false

        castJob?.cancel()
        castJob =
            scope.launch {
                proxy.start()
                val host = castHost(device)
                for (mode in ladder) {
                    val (variants, audioRanges) =
                        when (mode) {
                            CastMode.SEGMENTED_AV1 -> sources.av1 to sources.audioSegmentRanges
                            CastMode.SEGMENTED -> sources.h264 to sources.audioSegmentRanges
                            else -> sources.h264.map { it.copy(segmentRanges = null) } to null
                        }
                    val segmented = audioRanges != null
                    // A video that can't be registered says nothing about the renderer, so it isn't remembered.
                    val (castUrl, contentType) =
                        try {
                            if (mode == CastMode.MUXED) {
                                val url = sources.muxedUrl!!
                                val type = CastXml.guessContentType(url, "video/mp4")
                                proxy.registerStream(url, host, type, sources.headers) to type
                            } else {
                                proxy.registerHlsCast(
                                    host = host,
                                    videoVariants = variants,
                                    audioUrl = sources.audioUrl!!,
                                    audioMime = sources.audioMime,
                                    audioBitrate = sources.audioBitrate,
                                    audioCodec = sources.audioCodec,
                                    audioSegmentRanges = audioRanges,
                                    durationSeconds = sources.durationSeconds,
                                    headers = sources.headers,
                                ) to "application/vnd.apple.mpegurl"
                            }
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            Log.e(TAG, "Cast $mode registration failed: ${e.message}")
                            continue
                        }
                    Log.i(TAG, "Casting $mode: $castUrl")
                    ensureActive()
                    try {
                        startCast(device, CastItem(title), castUrl, contentType)
                        if (!segmented || awaitPlaying(device)) return@launch
                        Log.w(TAG, "Renderer did not start $mode within ${startTimeoutMs}ms, falling back")
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        Log.e(TAG, "Cast $mode failed: ${e.message}")
                    }
                    failedCastModes[deviceKey] = failedCastModes[deviceKey].orEmpty() + mode
                }
                _currentDevice.value = null
            }
        return true
    }

    /** The address the renderer can reach this Mac on, for the stream URLs it is handed. */
    private fun castHost(device: DlnaDevice): String =
        hostFor?.invoke(device)
            ?: CastNetwork.advertisedHostFor(
                rendererIp = runCatching { Url(device.location).host }.getOrNull(),
                addresses = CastNetwork.localAddresses(),
                answeredOn = device.localHost,
            ) ?: "127.0.0.1"

    private suspend fun startCast(
        device: DlnaDevice,
        item: CastItem,
        castUrl: String,
        contentType: String,
    ) {
        // Renderers still holding a previous session reject SetAVTransportURI with UPnP 701.
        ignoringFailure { transport.stop(device) }
        // Some only finish stopping after answering, and still reject the URI until then.
        withTimeoutOrNull(STOP_TIMEOUT_MS) {
            while (transport.state(device).let { it != null && it != "STOPPED" && it != "NO_MEDIA_PRESENT" }) delay(500)
        }
        transport.setUri(device, castUrl, CastXml.didlLite(castUrl, item, contentType))
        delay(500)
        // Renderers that buffer before answering can time Play out and still start playback.
        ignoringFailure { transport.play(device) }
        _currentDevice.value = device
    }

    private suspend fun ignoringFailure(action: suspend () -> Unit) {
        try {
            action()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "Renderer action failed: ${e.message}")
        }
    }

    private suspend fun awaitPlaying(device: DlnaDevice): Boolean =
        withTimeoutOrNull(startTimeoutMs) {
            while (transport.state(device) != "PLAYING") delay(1_000)
            true
        } ?: false

    /** Stops the renderer and shuts the proxy down. */
    fun disconnect() {
        stopDiscovery()
        castJob?.cancel()
        val device = _currentDevice.value
        _currentDevice.value = null
        if (device != null) scope.launch { ignoringFailure { transport.stop(device) } }
        proxy.stop()
    }

    private companion object {
        const val TAG = "DlnaCastManager"
        const val STOP_TIMEOUT_MS = 5_000L
        const val SEGMENTED_START_TIMEOUT_MS = 10_000L
    }
}
