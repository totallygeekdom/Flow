package io.github.aedev.flow.data.local

import kotlin.time.Clock

// Twins of the two Android records FlowNeuro reads (data/local/LikedVideosRepository.kt and
// ViewHistory.kt). Those files are mostly Room and DataStore code, so only the records are
// mirrored here. Keep the fields in step with upstream.

data class LikedVideoInfo(
    val videoId: String,
    val title: String,
    val thumbnail: String,
    val channelName: String,
    val likedAt: Long = Clock.System.now().toEpochMilliseconds(),
    val isMusic: Boolean = false,
    val channelId: String? = null,
    val durationSeconds: Int = 0,
)

data class VideoHistoryEntry(
    val videoId: String,
    val position: Long,
    val duration: Long,
    val timestamp: Long,
    val title: String,
    val thumbnailUrl: String,
    val channelName: String = "",
    val channelId: String = "",
    val isMusic: Boolean = false,
    val isShort: Boolean = false,
    val isLocal: Boolean = false,
) {
    val progressPercentage: Float
        get() = if (duration > 0) (position.toFloat() / duration.toFloat()) * 100f else 0f
}
