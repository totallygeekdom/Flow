package io.github.aedev.flow.shared

import io.github.aedev.flow.player.dlna.CastProxy
import io.github.aedev.flow.player.dlna.CastXml
import io.ktor.client.HttpClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Android's "Open in another player" (ExternalPlayerHandoff): YouTube's links need the client's own
 * user agent and keep picture and sound apart above 360p, so the other app is given a playlist from
 * the cast proxy, which listens on this Mac only.
 */
object FlowExternalPlayer {
    private val proxy by lazy { CastProxy(HttpClient(platformHttpEngine()), bindHost = "127.0.0.1") }
    private val lock = Mutex()

    /** The address another player can open, or null when this video can't be handed over. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun url(videoId: String, audioTrackId: String, stableVolume: Boolean): String? =
        lock.withLock {
            val player = FlowPlayer.player(videoId)
            // Android leaves live streams out: the proxy can't rewrite their segment list.
            if (player.refusal != null || player.isLive) return@withLock null
            val sources = castSources(player, audioTrackId, stableVolume)
            proxy.start()
            val separate = sources.h264.isNotEmpty() && sources.audioUrl != null
            // Android's order: cut into the files' segments, then whole files, then the one low-quality file.
            val segmented =
                sources.audioSegmentRanges?.takeIf { separate && sources.h264.all { it.segmentRanges != null } }
            if (segmented != null) {
                attempt { playlist(sources, sources.h264, segmented) }?.let { return@withLock it }
            }
            if (separate) {
                attempt { playlist(sources, sources.h264.map { it.copy(segmentRanges = null) }, null) }
                    ?.let { return@withLock it }
            }
            sources.muxedUrl?.let { muxed ->
                attempt { proxy.registerStream(muxed, HOST, CastXml.guessContentType(muxed, "video/mp4"), sources.headers) }
            }
        }

    private suspend fun playlist(
        sources: io.github.aedev.flow.player.dlna.CastSources,
        videos: List<io.github.aedev.flow.player.dlna.CastStreamVariant>,
        audioRanges: io.github.aedev.flow.player.dlna.CastSegmentRanges?,
    ): String =
        proxy.registerHlsCast(
            host = HOST,
            videoVariants = videos,
            audioUrl = sources.audioUrl!!,
            audioMime = sources.audioMime,
            audioBitrate = sources.audioBitrate,
            audioCodec = sources.audioCodec,
            audioSegmentRanges = audioRanges,
            durationSeconds = sources.durationSeconds,
            headers = sources.headers,
        )

    private suspend fun attempt(register: suspend () -> String): String? =
        try {
            register()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }

    private const val HOST = "127.0.0.1"
}
