// Twin of the two rules in app/src/main/java/io/github/aedev/flow/data/shorts/ShortsWatchHistory.kt
// (the rest of that file writes Android's history).
package io.github.aedev.flow.data.shorts

import io.github.aedev.flow.data.local.dao.WatchProgress

/** Past this fraction a Short is finished, and history records it as played to the end. */
const val SHORT_COMPLETE_FRACTION = 0.9f

internal fun isShortComplete(
    positionMs: Long,
    durationMs: Long,
): Boolean = durationMs > 0L && positionMs >= (durationMs * SHORT_COMPLETE_FRACTION).toLong()

/** The reels every Shorts filter hides. */
internal fun List<WatchProgress>.finishedShortIds(): Set<String> =
    filter { isShortComplete(it.position, it.duration) }.mapTo(HashSet()) { it.videoId }
