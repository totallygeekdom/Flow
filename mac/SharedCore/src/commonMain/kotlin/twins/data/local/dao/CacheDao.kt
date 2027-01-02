// Twin of the subscription-feed half of app/src/main/java/io/github/aedev/flow/data/local/dao/CacheDao.kt:
// the same operations on rows kept in memory and saved to one JSON file.
package io.github.aedev.flow.data.local.dao

import io.github.aedev.flow.data.local.JsonFile
import io.github.aedev.flow.data.local.entity.SubscriptionFeedEntity
import io.github.aedev.flow.shared.compat.File
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer

data class ChannelLatestUploadRow(val channelId: String, val latestUploadAt: Long)

data class ChannelNameRow(val channelId: String, val channelName: String)

private typealias Rows = LinkedHashMap<String, SubscriptionFeedEntity>

class CacheDao(file: File) {
    private val store = JsonFile(file, ListSerializer(SubscriptionFeedEntity.serializer()))
    private val rows = MutableStateFlow<Map<String, SubscriptionFeedEntity>>(store.read().orEmpty().associateBy { it.videoId })
    private val writing = Mutex()

    private class Transaction(val rows: Rows) : AbstractCoroutineContextElement(Key) {
        var changed = false

        companion object Key : CoroutineContext.Key<Transaction>
    }

    /** Runs [block] as one change: observers and the file see all of it or none of it. */
    suspend fun <R> transaction(block: suspend () -> R): R {
        if (currentCoroutineContext()[Transaction.Key] != null) return block()
        return writing.withLock {
            val transaction = Transaction(LinkedHashMap(rows.value))
            val result = withContext(transaction) { block() }
            if (transaction.changed) {
                // Saved before anyone sees it, so what has been on screen survives a quit.
                store.write(transaction.rows.values.toList())
                rows.value = transaction.rows
            }
            result
        }
    }

    private suspend fun edit(change: (Rows) -> Boolean) {
        transaction {
            val transaction = currentCoroutineContext()[Transaction.Key]!!
            if (change(transaction.rows)) transaction.changed = true
        }
    }

    /** Inside a transaction, its own uncommitted rows. */
    private suspend fun current(): Collection<SubscriptionFeedEntity> =
        (currentCoroutineContext()[Transaction.Key]?.rows ?: rows.value).values

    fun getSubscriptionFeed(): Flow<List<SubscriptionFeedEntity>> =
        rows.map { all -> all.values.sortedByDescending { it.timestamp }.take(FEED_LIMIT) }

    fun observeSubscriptionFeedForChannels(channelIds: List<String>): Flow<List<SubscriptionFeedEntity>> {
        val ids = channelIds.toHashSet()
        return rows.map { all ->
            all.values.filter { it.channelId in ids || it.feedChannelId in ids }.sortedByDescending { it.timestamp }
        }
    }

    suspend fun getSubscriptionFeedCount(): Int = current().size

    suspend fun subscriptionUploadChannelIds(): List<String> =
        current().filter { it.feedChannelId.isEmpty() }.map { it.channelId }.distinct()

    suspend fun getSubscriptionFeedForChannels(channelIds: List<String>): List<SubscriptionFeedEntity> {
        val ids = channelIds.toHashSet()
        return current().filter { it.channelId in ids }
    }

    suspend fun scheduledStreamsStartedBetween(from: Long, until: Long, limit: Int): List<SubscriptionFeedEntity> =
        current().filter { it.isLive && it.isUpcoming && it.timestamp in from..until }
            .sortedByDescending { it.timestamp }.take(limit)

    suspend fun getSubscriptionFeedRow(videoId: String): SubscriptionFeedEntity? = current().firstOrNull { it.videoId == videoId }

    suspend fun subscriptionLatestUploads(): List<ChannelLatestUploadRow> =
        current()
            .filter { it.feedChannelId.isEmpty() }
            .groupBy { it.channelId }
            .map { (id, uploads) -> ChannelLatestUploadRow(id, uploads.maxOf { it.timestamp }) }

    suspend fun insertSubscriptionFeed(videos: List<SubscriptionFeedEntity>) =
        edit { rows ->
            videos.forEach { rows[it.videoId] = it }
            videos.isNotEmpty()
        }

    suspend fun insertSubscriptionFeedIfAbsent(videos: List<SubscriptionFeedEntity>) =
        edit { rows ->
            var added = false
            videos.forEach {
                if (it.videoId !in rows) {
                    rows[it.videoId] = it
                    added = true
                }
            }
            added
        }

    suspend fun updateSubscriptionFeedMetadata(
        videoId: String,
        title: String,
        channelName: String,
        channelId: String,
        thumbnailUrl: String,
        duration: Int,
        viewCount: Long,
        isLive: Boolean,
        isUpcoming: Boolean,
        uploadDate: String,
        timestamp: Long,
        timestampIsExact: Boolean,
    ): Int {
        var updated = 0
        edit { rows ->
            val row = rows[videoId] ?: return@edit false
            updated = 1
            rows[videoId] =
                row.copy(
                    title = title,
                    channelName = channelName,
                    channelId = channelId,
                    thumbnailUrl = thumbnailUrl,
                    duration = duration,
                    viewCount = viewCount,
                    isLive = isLive,
                    isUpcoming = isUpcoming,
                    uploadDate = uploadDate,
                    timestamp = timestamp,
                    timestampIsExact = timestampIsExact,
                )
            true
        }
        return updated
    }

    private suspend fun deleteWhere(matches: (SubscriptionFeedEntity) -> Boolean) =
        edit { rows -> rows.values.removeAll(matches) }

    suspend fun deleteSubscriptionFeedForChannel(channelId: String) =
        deleteWhere { it.channelId == channelId || it.feedChannelId == channelId }

    suspend fun deleteSubscriptionFeedForChannels(channelIds: List<String>) {
        val ids = channelIds.toHashSet()
        deleteWhere { it.channelId in ids && it.feedChannelId.isEmpty() }
    }

    suspend fun deleteCollaborationsFrom(feedChannelId: String) = deleteWhere { it.feedChannelId == feedChannelId }

    suspend fun deleteCollaborations() = deleteWhere { it.feedChannelId.isNotEmpty() }

    suspend fun pruneSubscriptionFeedOlderThan(cutoffMillis: Long) =
        deleteWhere { !it.isUpcoming && it.timestamp > 0 && it.timestamp < cutoffMillis }

    suspend fun clearSubscriptionFeed() = deleteWhere { true }

    suspend fun replaceCollaborations(feedChannelId: String, rows: List<SubscriptionFeedEntity>) =
        transaction {
            deleteCollaborationsFrom(feedChannelId)
            insertSubscriptionFeedIfAbsent(rows)
        }

    private companion object {
        const val FEED_LIMIT = 1500
    }
}
