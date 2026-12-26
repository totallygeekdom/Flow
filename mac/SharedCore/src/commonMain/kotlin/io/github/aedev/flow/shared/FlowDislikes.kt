package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import kotlinx.coroutines.withTimeoutOrNull

/** Return YouTube Dislike's counts; -1 where it has none. */
class SharedVoteCounts(val likes: Long, val dislikes: Long)

/**
 * Android's Return YouTube Dislike request, with the 5 seconds its player waits. The Mac keeps the
 * switch, and as on Android only uses the likes when the watch page gave none.
 */
object FlowDislikes {
    suspend fun counts(videoId: String): SharedVoteCounts? {
        val response = withTimeoutOrNull(5_000L) { YouTube.returnYouTubeDislike(videoId).getOrNull() } ?: return null
        return SharedVoteCounts(
            likes = response.likes?.toLong()?.takeIf { it >= 0 } ?: -1,
            dislikes = response.dislikes?.toLong()?.takeIf { it >= 0 } ?: -1,
        )
    }
}
