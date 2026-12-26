// Twin of the history rows the Subscriptions code reads (app/.../data/local/dao/WatchHistoryDao.kt).
// The Mac app owns its history and hands it over whenever it changes.
package io.github.aedev.flow.data.local.dao

import kotlinx.coroutines.flow.MutableStateFlow

data class WatchProgress(
    val videoId: String,
    val position: Long,
    val duration: Long,
    val timestamp: Long,
    val isMusic: Boolean = false,
    val isLocal: Boolean = false,
    val isShort: Boolean = false,
)

data class ChannelWatchCount(val channelId: String, val watched: Int)

class WatchHistoryDao {
    internal val rows = MutableStateFlow<List<WatchProgress>>(emptyList())
    private var channelIds: Map<String, String> = emptyMap()

    /** [channels] maps a video to its channel, for the Most watched sort. */
    internal fun replace(history: List<WatchProgress>, channels: Map<String, String>) {
        channelIds = channels
        rows.value = history
    }

    /** Every channel in watch history, so the recap doesn't call them new discoveries. */
    suspend fun getWatchedChannelIds(): List<String> = channelIds.values.filter(String::isNotEmpty).distinct()

    suspend fun watchedCountByChannel(): List<ChannelWatchCount> =
        rows.value
            .mapNotNull { row -> channelIds[row.videoId]?.takeIf(String::isNotEmpty) }
            .groupingBy { it }
            .eachCount()
            .map { (channelId, watched) -> ChannelWatchCount(channelId, watched) }
}
