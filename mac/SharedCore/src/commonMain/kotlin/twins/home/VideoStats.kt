package io.github.aedev.flow.data.stats

import io.github.aedev.flow.shared.compat.Context
import kotlinx.serialization.json.Json

/**
 * Twin of the one thing the Watched chip reads from Android's watch stats: how often each video
 * has been watched. Android splits the counts by month; the chip only adds them up.
 */
class VideoStatsRecorder(context: Context) {
    class Month(val videoViews: Map<String, Int>)

    class Ledger(val months: Map<String, Month>)

    private val file = context.filesDir.resolve("video_views.json")
    private val json = Json
    private var views: Map<String, Int> =
        file.takeIf { it.exists() }?.let { runCatching { json.decodeFromString<Map<String, Int>>(it.readText()) }.getOrNull() }.orEmpty()

    /** A view that counted: at least a fifth of the video, as Android counts it. */
    fun recordView(videoId: String) {
        // Re-added at the end, so the cap drops the videos not watched for longest.
        val count = (views[videoId] ?: 0) + 1
        views = ((views - videoId) + (videoId to count)).entries.toList().takeLast(CAP).associate { it.key to it.value }
        runCatching { file.writeText(json.encodeToString(views)) }
    }

    suspend fun snapshot(): Ledger = Ledger(mapOf("all" to Month(views)))

    private companion object {
        const val CAP = 3_000
    }
}
