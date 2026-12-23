package io.github.aedev.flow.data.subscriptions

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.shared.MacHomeData
import io.github.aedev.flow.shared.StoredVideo
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.System
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.serialization.json.Json

/**
 * Twin of the parts of SubscriptionFeedRepository Home uses. The store is the Subscriptions
 * page's RSS rows plus what Home's top-up read from channel tabs, which is where lengths come
 * from: RSS has none, and Home only shows a followed upload once it has one.
 */
class SubscriptionFeedRepository(context: Context) {
    private val file = context.filesDir.resolve("home_subscription_uploads.json")
    private val json = Json { ignoreUnknownKeys = true }
    private val tabUploads = MutableStateFlow(load())

    private fun load(): List<Video> =
        file.takeIf { it.exists() }
            ?.let { runCatching { json.decodeFromString<List<StoredVideo>>(it.readText()) }.getOrNull() }
            .orEmpty()
            .map { it.toVideo() }

    fun observeFeed(): Flow<List<Video>> =
        combine(MacHomeData.rssFeed, tabUploads) { rss, tabs ->
            val byId = tabs.associateBy { it.id }
            val followed = MacHomeData.subscriptions.value.mapTo(HashSet()) { it.channelId }
            val enriched =
                rss.map { row ->
                    val known = byId[row.id] ?: return@map row
                    row.copy(
                        duration = if (row.duration > 0) row.duration else known.duration,
                        isShort = row.isShort || known.isShort,
                        isLive = row.isLive || known.isLive,
                        isUpcoming = row.isUpcoming || known.isUpcoming,
                        viewCount = maxOf(row.viewCount, known.viewCount),
                    )
                }
            val rssIds = rss.mapTo(HashSet()) { it.id }
            (enriched + tabs.filter { it.id !in rssIds })
                .filter { it.channelId in followed }
                .sortedByDescending { it.timestamp }
        }

    suspend fun mergeChannelTabUploads(uploads: List<Video>) {
        val cutoff = System.currentTimeMillis() - WINDOW_MS
        val recent = uploads.filter { it.timestamp > cutoff }
        if (recent.isEmpty()) return
        val merged = (recent + tabUploads.value).distinctBy { it.id }.filter { it.timestamp > cutoff }.take(CAP)
        tabUploads.value = merged
        runCatching { file.writeText(json.encodeToString(merged.map { StoredVideo.of(it) })) }
    }

    private companion object {
        const val WINDOW_MS = 30L * 24L * 60L * 60L * 1000L
        const val CAP = 2_000
    }
}
