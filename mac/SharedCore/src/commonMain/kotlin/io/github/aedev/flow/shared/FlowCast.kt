package io.github.aedev.flow.shared

import io.github.aedev.flow.player.dlna.CastSegmentRanges
import io.github.aedev.flow.player.dlna.CastSources
import io.github.aedev.flow.player.dlna.CastStreamVariant
import io.github.aedev.flow.player.dlna.DlnaCastManager
import io.github.aedev.flow.player.dlna.LocalIpv4
import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import kotlin.coroutines.cancellation.CancellationException

/** This device's IPv4 addresses, with their prefix lengths. */
internal expect fun localIpv4Addresses(): List<LocalIpv4>

/**
 * A UDP socket for SSDP searches, sending out of one interface (or the default route when both are
 * null) and hearing the answers sent back to it.
 */
internal expect class SsdpSocket(interfaceName: String?, ip: String?) {
    fun send(data: ByteArray, host: String, port: Int)

    /** The next answer, or null when none came within [timeoutMillis]. */
    fun receive(timeoutMillis: Int): String?

    fun close()
}

/** A renderer on the network. */
class SharedCastDevice(val id: String, val name: String)

class SharedCastState(
    val devices: List<SharedCastDevice>,
    val isDiscovering: Boolean,
    /** The renderer a video is playing on. */
    val castingTo: SharedCastDevice?,
)

/** Android's "Cast to TV" (DLNA / UPnP). Google Cast devices aren't supported there either. */
object FlowCast {
    private val manager by lazy {
        DlnaCastManager(
            HttpClient(platformHttpEngine()) {
                // Android's 8 seconds to connect and to answer.
                install(HttpTimeout) {
                    connectTimeoutMillis = 8_000
                    socketTimeoutMillis = 8_000
                }
            },
        )
    }

    /** Calls [onChange] on the main thread with the current state and then on every change. */
    fun observe(onChange: (SharedCastState) -> Unit) {
        CoroutineScope(Dispatchers.Main + SupervisorJob()).launch {
            combine(manager.devices, manager.isDiscovering, manager.currentDevice) { devices, discovering, current ->
                SharedCastState(
                    devices = devices.map { SharedCastDevice(it.usn, it.friendlyName) },
                    isDiscovering = discovering,
                    castingTo = current?.let { SharedCastDevice(it.usn, it.friendlyName) },
                )
            }.collect { onChange(it) }
        }
    }

    fun startDiscovery() = manager.startDiscovery()

    fun stopDiscovery() = manager.stopDiscovery()

    fun disconnect() = manager.disconnect()

    /**
     * Asks YouTube for the video's streams and sends them to the renderer [deviceId].
     *
     * @param audioTrackId the dub being listened to, or empty for the video's own.
     * @return false when the video has no stream a renderer can be sent.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun cast(
        deviceId: String,
        videoId: String,
        title: String,
        audioTrackId: String,
        stableVolume: Boolean,
    ): Boolean {
        val device = manager.devices.value.firstOrNull { it.usn == deviceId } ?: return false
        val player = FlowPlayer.player(videoId)
        if (player.refusal != null) return false
        return manager.cast(device, title, castSources(player, audioTrackId, stableVolume))
    }
}

/** Android's castStreamInfo choice of streams. */
internal fun castSources(
    player: SharedPlayer,
    audioTrackId: String = "",
    stableVolume: Boolean = false,
): CastSources {
    // A live stream is one playlist, which the renderer is handed as it is.
    val videos = if (player.isLive) emptyList() else player.adaptiveFormats.filter { it.mimeType.startsWith("video/") }

    fun best(codecPrefix: String): List<CastStreamVariant> =
        listOfNotNull(
            videos
                .filter { it.height > 0 && it.url.isNotEmpty() && codecOf(it.mimeType).startsWith(codecPrefix) }
                // Renderers start on the first variant listed, and each one is probed before they get the playlist.
                .maxByOrNull { qualityHeight(it) },
        ).map { stream ->
            CastStreamVariant(
                url = stream.url,
                width = stream.width.takeIf { it > 0 } ?: (stream.height * 16 / 9),
                height = stream.height,
                bitrate = stream.bitrate.takeIf { it > 0 } ?: 2_500_000,
                mime = "video/mp4",
                codec = codecOf(stream.mimeType).ifBlank { "avc1.64001F" },
                segmentRanges = segmentRanges(stream),
            )
        }
    val h264 = best("avc1")
    // H.264 stops at 1080p, so AV1 is only worth trying when it goes higher.
    val av1 = best("av01").filter { it.height > (h264.firstOrNull()?.height ?: 0) }

    val allAudio = if (player.isLive) emptyList() else player.allAudio
    val track =
        allAudio.filter { audioTrackId.isNotEmpty() && it.audioTrackId == audioTrackId }
            .ifEmpty { allAudio.filter { it.isDefaultAudioTrack } }
            .ifEmpty { allAudio }
    val audio =
        track
            .filter { it.mimeType.startsWith("audio/mp4") }
            .let { mp4 -> mp4.filter { it.isStableVolume == stableVolume }.ifEmpty { mp4 } }
            .maxByOrNull { it.bitrate }

    val muxed = player.muxedFormats.filter { it.height > 0 }.maxByOrNull { qualityHeight(it) }

    return CastSources(
        h264 = h264,
        av1 = av1,
        audioUrl = audio?.url,
        audioMime = "audio/mp4",
        audioBitrate = audio?.bitrate?.takeIf { it > 0 } ?: 128_000,
        audioCodec = audio?.let { codecOf(it.mimeType) }?.ifBlank { null } ?: "mp4a.40.2",
        audioSegmentRanges = audio?.let(::segmentRanges),
        muxedUrl = (muxed?.url ?: player.hlsManifestUrl)?.takeIf { it.isNotEmpty() },
        durationSeconds = player.lengthSeconds,
        headers = if (player.userAgent.isEmpty()) emptyMap() else mapOf("User-Agent" to player.userAgent),
    )
}

/** `avc1.64001F` out of `video/mp4; codecs="avc1.64001F"`. */
private fun codecOf(mimeType: String): String = mimeType.substringAfter("codecs=\"", "").substringBefore('"')

/** The number in "1080p60", or the picture's short side. */
private fun qualityHeight(stream: SharedStream): Int =
    stream.qualityLabel?.substringBefore('p')?.toIntOrNull()
        ?: if (stream.width > 0) minOf(stream.width, stream.height) else stream.height

private fun segmentRanges(stream: SharedStream): CastSegmentRanges? {
    if (stream.initStart < 0 || stream.initEnd <= stream.initStart) return null
    if (stream.indexStart < 0 || stream.indexEnd <= stream.indexStart) return null
    return CastSegmentRanges(init = stream.initStart..stream.initEnd, index = stream.indexStart..stream.indexEnd)
}
