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

/**
 * A chosen quality over HLS. Android plays one stream of the picked quality and never steps down by
 * itself. An HLS player picks among all the qualities by bandwidth, so it is handed a master
 * playlist with only that one left in it.
 */
object FlowHls {
    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** Null when the playlist can't be fetched or cut down. */
    @Throws(CancellationException::class)
    suspend fun pinned(url: String, userAgent: String, target: Int, live: Boolean): PinnedHls? =
        try {
            val response = client.get(url) { header("User-Agent", userAgent) }
            if (response.status.isSuccess()) pin(response.bodyAsText(), target, live) else null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }

    /**
     * A video takes the quality closest to [target], as Android's ServicePlaybackStreamSelector does;
     * a [live] stream the best one at or under it (LiveQualitySelection).
     */
    fun pin(master: String, target: Int, live: Boolean): PinnedHls? {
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
                            h264 = "avc1" in line,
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
        val offered = variants.map { it.quality }.distinct().sortedDescending()
        val quality =
            if (live) {
                LiveQualitySelection.snapToOffered(target, offered)
            } else {
                offered.minByOrNull { abs(it - target) }
            } ?: return null
        val same = variants.filter { it.quality == quality }
        // H.264 plays on every Mac. Above 1080p YouTube only has VP9, which stays.
        val best =
            same.filter { it.h264 }.ifEmpty { same }
                .maxWith(compareBy<Variant> { it.frameRate }.thenBy { it.bandwidth })
        return PinnedHls((kept + best.info + best.uri).joinToString("\n", postfix = "\n"), quality)
    }

    /** The number in "1080p": the short side, or what a wide picture's length stands for. */
    private fun qualityOf(width: Int, height: Int): Int = maxOf(minOf(width, height), (maxOf(width, height) * 9 / 16.0).roundToInt())

    private class Variant(
        val info: String,
        val uri: String,
        val quality: Int,
        val h264: Boolean,
        val frameRate: Double,
        val bandwidth: Long,
    )

    private const val STREAM = "#EXT-X-STREAM-INF:"
    private val RESOLUTION = Regex("""[:,]RESOLUTION=(\d+)x(\d+)""")
    private val FRAME_RATE = Regex("""[:,]FRAME-RATE=([\d.]+)""")
    private val BANDWIDTH = Regex("""[:,]BANDWIDTH=(\d+)""")
    private val RELATIVE_URI = Regex("""[:,]URI="(?!https://)""")
}
