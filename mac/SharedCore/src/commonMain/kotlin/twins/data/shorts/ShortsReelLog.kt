package io.github.aedev.flow.data.shorts.log

import io.github.aedev.flow.data.shorts.feed.ShortsReelOrigin

/** Twin of Android's diagnostics log of Shorts reels, which the Mac doesn't record. */
class ShortsReelLog {
    suspend fun isRecording(): Boolean = false

    internal fun served(@Suppress("UNUSED_PARAMETER") page: Map<String, ShortsReelOrigin>) = Unit
}
