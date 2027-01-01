// Twin of app/src/main/java/io/github/aedev/flow/data/local/SubscriptionRepository.kt. The Mac
// app owns the subscription list and hands it over whenever it changes; this keeps what else
// Android stores per channel: its last fetch, its bell and the new-upload check's bookkeeping.
package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.local.dao.CacheDao
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.shared.compat.synchronized
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

data class ChannelSubscription(
    val channelId: String,
    val channelName: String,
    val channelThumbnail: String,
    val subscribedAt: Long = 0L,
    val lastVideoId: String? = null,
    val lastCheckTime: Long = 0L,
    val isNotificationEnabled: Boolean = false,
    val isMusic: Boolean = false,
    /** When the subscription feed last fetched this channel; 0 means never. */
    val lastFeedFetchAt: Long = 0L,
)

/** What Android's subscription table keeps about a channel that the app's library doesn't. */
@Serializable
private data class ChannelState(
    val subscribedAt: Long = 0L,
    val lastVideoId: String? = null,
    val lastCheckTime: Long = 0L,
    val notify: Boolean = false,
)

class SubscriptionRepository(
    file: File,
    stateFile: File,
    private val cacheDao: CacheDao,
) {
    private val store = JsonFile(file, MapSerializer(String.serializer(), Long.serializer()))
    private val fetchedAt = HashMap(store.read().orEmpty())

    private val stateStore = JsonFile(stateFile, MapSerializer(String.serializer(), ChannelState.serializer()))
    private val stored = stateStore.read()
    private val states = HashMap(stored.orEmpty())

    /** Channels already subscribed when this file first appears were followed before now. */
    private var firstHandover = stored == null

    /** Null until the app has handed its list over, so nothing acts on an empty one. */
    private val channels = MutableStateFlow<List<ChannelSubscription>?>(null)

    /** The app's subscriptions, newest first as Android orders them. Unfollowed channels' rows are dropped. */
    internal suspend fun replace(subscriptions: List<ChannelSubscription>) {
        val before = channels.value
        val merged =
            synchronized(this) {
                val now = if (firstHandover) 0L else System.currentTimeMillis()
                firstHandover = false
                subscriptions.map { channel ->
                    val state = states.getOrPut(channel.channelId) { ChannelState(subscribedAt = now) }
                    channel.copy(
                        lastFeedFetchAt = fetchedAt[channel.channelId] ?: 0L,
                        subscribedAt = state.subscribedAt,
                        lastVideoId = state.lastVideoId,
                        lastCheckTime = state.lastCheckTime,
                        isNotificationEnabled = state.notify,
                    )
                }.also {
                    val ids = subscriptions.mapTo(HashSet()) { it.channelId }
                    if (before != null) states.keys.retainAll(ids)
                    stateStore.write(states)
                }
            }
        val kept = subscriptions.mapTo(HashSet()) { it.channelId }
        val removed = before.orEmpty().map { it.channelId }.filterNot { it in kept }
        removed.forEach { cacheDao.deleteSubscriptionFeedForChannel(it) }
        channels.value = merged
    }

    fun getAllSubscriptions(): Flow<List<ChannelSubscription>> = channels.filterNotNull()

    suspend fun getAllSubscriptionIds(): Set<String> = getAllSubscriptions().first().mapTo(HashSet()) { it.channelId }

    fun getSubscription(channelId: String): Flow<ChannelSubscription?> =
        getAllSubscriptions().map { all -> all.firstOrNull { it.channelId == channelId } }

    suspend fun subscribe(channel: ChannelSubscription) {
        val all = channels.value.orEmpty()
        if (all.none { it.channelId == channel.channelId }) replace(listOf(channel) + all)
    }

    suspend fun unsubscribe(channelId: String) = replace(channels.value.orEmpty().filterNot { it.channelId == channelId })

    suspend fun updateNotificationState(channelId: String, enabled: Boolean) =
        change(channelId) { it.copy(notify = enabled) }

    suspend fun updateChannelLatestVideo(channelId: String, videoId: String) =
        change(channelId) { it.copy(lastVideoId = videoId, lastCheckTime = System.currentTimeMillis()) }

    private fun change(channelId: String, edit: (ChannelState) -> ChannelState) {
        val state =
            synchronized(this) {
                val state = edit(states[channelId] ?: ChannelState())
                states[channelId] = state
                stateStore.write(states)
                state
            }
        channels.value =
            channels.value?.map {
                if (it.channelId != channelId) {
                    it
                } else {
                    it.copy(
                        isNotificationEnabled = state.notify,
                        lastVideoId = state.lastVideoId,
                        lastCheckTime = state.lastCheckTime,
                    )
                }
            }
    }

    suspend fun markFeedFetched(channelIds: Collection<String>, fetchedAt: Long) {
        if (channelIds.isEmpty()) return
        val ids = channelIds.toHashSet()
        synchronized(this) {
            ids.forEach { this.fetchedAt[it] = fetchedAt }
            store.write(this.fetchedAt)
        }
        channels.value = channels.value?.map { if (it.channelId in ids) it.copy(lastFeedFetchAt = fetchedAt) else it }
    }
}
