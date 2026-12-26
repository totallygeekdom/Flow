package io.github.aedev.flow.shared

import io.github.aedev.flow.player.quality.LiveQualitySelection
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsText
import io.ktor.http.isSuccess
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.abs
import kotlin.math.roundToInt

/** [playlist] offers only one picture; [quality] is its class (1080 for "1080p"). */
class PinnedHls(val playlist: String, val quality: Int)

/** One quality a playlist offers, with its fastest frame rate. */
class HlsQuality(val quality: Int, val frameRate: Int)

/** What this Mac decodes besides H.264, which every one does. */
class HlsDecoders(val vp9: Boolean, val av1: Boolean)

/**
 * A chosen quality over HLS. Android plays one stream of the picked quality and never steps down by
 * itself. An HLS player picks among all the qualities by bandwidth, so it is handed a master
 * playlist with only that one left in it.
 */
object FlowHls {
    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** The master playlist, or null when it can't be fetched. */
    @Throws(CancellationException::class)
    suspend fun master(url: String, userAgent: String): String? =
        try {
            val response = client.get(url) { header("User-Agent", userAgent) }
            if (response.status.isSuccess()) response.bodyAsText() else null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }

    /** What a video's quality menu lists, best first. */
    fun qualities(master: String, decoders: HlsDecoders): List<HlsQuality> =
        parse(master)
            ?.playable(decoders)
            ?.groupBy { it.quality }
            ?.map { (quality, same) -> HlsQuality(quality, same.maxOf { it.frameRate }.roundToInt()) }
            ?.sortedByDescending { it.quality }
            .orEmpty()

    /**
     * A video takes the quality closest to [target], as Android's ServicePlaybackStreamSelector does;
     * a [live] stream the best one at or under it (LiveQualitySelection). Null when the playlist
     * can't be cut down.
     */
    fun pin(master: String, target: Int, live: Boolean, decoders: HlsDecoders): PinnedHls? {
        val parsed = parse(master) ?: return null
        val variants = parsed.playable(decoders)
        val offered = variants.map { it.quality }.distinct().sortedDescending()
        val quality =
            if (live) {
                LiveQualitySelection.snapToOffered(target, offered)
            } else {
                offered.minByOrNull { abs(it - target) }
            } ?: return null
        val best =
            variants
                .filter { it.quality == quality }
                // Android's codec order: H.264 before the others when a quality has both.
                .sortedWith(compareBy<Variant> { it.codec }.thenByDescending { it.frameRate }.thenByDescending { it.bandwidth })
                .first()
        return PinnedHls((parsed.header + best.info + best.uri).joinToString("\n", postfix = "\n"), quality)
    }

    private fun parse(master: String): Master? {
        val lines = master.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val kept = mutableListOf<String>()
        val variants = mutableListOf<Variant>()
        var index = 0
        while (index < lines.size) {
            val line = lines[index++]
            when {
                line.startsWith(STREAM) -> {
                    val uri = lines.getOrNull(index++) ?: return null
                    // The playlist is served from the app, where a relative address leads nowhere.
                    if (!uri.startsWith("https://")) return null
                    val size = RESOLUTION.find(line) ?: continue
                    val (width, height) = size.destructured
                    variants +=
                        Variant(
                            line,
                            uri,
                            qualityOf(width.toInt(), height.toInt()),
                            codec =
                                when {
                                    "avc1" in line -> Codec.H264
                                    "vp09" in line || "vp9" in line -> Codec.VP9
                                    "av01" in line -> Codec.AV1
                                    else -> Codec.OTHER
                                },
                            frameRate = FRAME_RATE.find(line)?.groupValues?.get(1)?.toDoubleOrNull() ?: 0.0,
                            bandwidth = BANDWIDTH.find(line)?.groupValues?.get(1)?.toLongOrNull() ?: 0,
                        )
                }
                line.startsWith("#EXT-X-I-FRAME-STREAM-INF:") -> Unit
                else -> {
                    if (line.startsWith("#EXT-X-MEDIA:") && RELATIVE_URI.containsMatchIn(line)) return null
                    kept += line
                }
            }
        }
        return Master(kept, variants)
    }

    /** The number in "1080p": the short side, or what a wide picture's length stands for. */
    private fun qualityOf(width: Int, height: Int): Int = maxOf(minOf(width, height), (maxOf(width, height) * 9 / 16.0).roundToInt())

    private class Master(val header: List<String>, val variants: List<Variant>) {
        /** Without a codec this Mac can't decode. One with no codec named is taken on trust. */
        fun playable(decoders: HlsDecoders) =
            variants.filter { (it.codec != Codec.VP9 || decoders.vp9) && (it.codec != Codec.AV1 || decoders.av1) }
    }

    /** In the order they're preferred. */
    private enum class Codec { H264, VP9, AV1, OTHER }

    private class Variant(
        val info: String,
        val uri: String,
        val quality: Int,
        val codec: Codec,
        val frameRate: Double,
        val bandwidth: Long,
    )

    private const val STREAM = "#EXT-X-STREAM-INF:"
    private val RESOLUTION = Regex("""[:,]RESOLUTION=(\d+)x(\d+)""")
    private val FRAME_RATE = Regex("""[:,]FRAME-RATE=([\d.]+)""")
    private val BANDWIDTH = Regex("""[:,]BANDWIDTH=(\d+)""")
    private val RELATIVE_URI = Regex("""[:,]URI="(?!https://)""")
}
