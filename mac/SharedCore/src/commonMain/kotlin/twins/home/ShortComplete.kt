package io.github.aedev.flow.data.shorts

/** From data/shorts/ShortsWatchHistory.kt, the rest of which needs Room. */
const val SHORT_COMPLETE_FRACTION = 0.9f

internal fun isShortComplete(positionMs: Long, durationMs: Long): Boolean =
    durationMs > 0L && positionMs >= (durationMs * SHORT_COMPLETE_FRACTION).toLong()
