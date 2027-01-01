package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import kotlinx.coroutines.withTimeoutOrNull

/** YouTube's own wording, if it gave one, and how long it shows the label. */
class SharedPaidPromotion(val text: String?, val durationMs: Long)

/**
 * Android's paid promotion request, with the 8 seconds its player waits. Null when the video
 * declared none. The Mac keeps the switch.
 */
object FlowPaidPromotion {
    suspend fun label(videoId: String): SharedPaidPromotion? {
        val label = withTimeoutOrNull(8_000L) { YouTube.paidPromotion(videoId).getOrNull() } ?: return null
        return SharedPaidPromotion(label.text, label.durationMs)
    }
}
