package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.account.HomeSource
import io.github.aedev.flow.shared.FlowDeepFlow
import io.github.aedev.flow.shared.KeyValueStore
import io.github.aedev.flow.shared.MacHomeData
import io.github.aedev.flow.shared.SharedSettings
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.synchronized
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map

/**
 * Twin of the PlayerPreferences settings the shared code reads, with Android's starting values.
 * The Subscriptions ones live in UserDefaults under the keys named here, which the Mac's Settings
 * also use; after changing one there, call [settingsChanged]. Home's come from the Swift app
 * (SharedSettings and MacHomeData).
 */
class PlayerPreferences(@Suppress("UNUSED_PARAMETER") context: Context) {
    val homeTitlePhrases: Flow<Boolean> get() = flowOf(SharedSettings.neuroTitleSearches)

    suspend fun isDeepFlowCurrentlyActive(): Boolean = FlowDeepFlow.isActive()

    val trendingRegion: Flow<String> get() = MacHomeData.settings.map { it.region }
    val homeSubscriptionsEnabled: Flow<Boolean> get() = MacHomeData.settings.map { it.subscriptionsOnHome }
    val effectiveHomeShortsShelfEnabled: Flow<Boolean> get() = MacHomeData.settings.map { it.shortsShelf }

    /** Where the rotation through a long subscription list has got to; kept between launches. */
    val homeSubsRotationCursor: Flow<Int>
        get() = flowOf(rotationFile.takeIf { it.exists() }?.let { runCatching { it.readText().trim().toInt() }.getOrNull() } ?: 0)

    suspend fun setHomeSubsRotationCursor(cursor: Int) {
        runCatching { rotationFile.writeText(cursor.toString()) }
    }

    private val rotationFile get() = MacHomeData.requireContext().filesDir.resolve("home_subs_cursor")

    // Android's "keep Home close to your taste"; off until the Mac offers it.
    val homeNarrowTaste = boolean("homeNarrowTaste", false)
    val subscriptionGroupsEnabled = boolean("subsGroupsEnabled", true)

    /** Playback that gave up for a passing reason. The Mac keeps no such marks. */
    val failedPlaybackMarks: Flow<Map<String, Long>> = flowOf(emptyMap())

    val notifScheduledEnabled = boolean("notifScheduledEnabled", true)
    val mutedShortsChannels = stringSet("notifMutedShorts")
    val mutedLiveChannels = stringSet("notifMutedLive")

    /** The Mac has no account to take Home from. */
    val homeSource: Flow<HomeSource> = flowOf(HomeSource.FLOW)

    // Subscriptions: what the feed shows.
    val subscriptionShowVideos = boolean("subsShowVideos", true)
    val subscriptionShowLive = boolean("subsShowLive", true)
    val subscriptionShowUpcoming = boolean("subsShowUpcoming", true)
    private val subscriptionShowShorts = boolean("subsShowShorts", true)
    private val shortsContentEnabled = boolean("shortsContentEnabled", true)
    private val shortsShelfEnabled = boolean("subsShortsShelf", true)
    val effectiveSubscriptionShowShorts = combine(shortsContentEnabled, subscriptionShowShorts) { all, own -> all && own }
    val effectiveShortsShelfEnabled = combine(shortsContentEnabled, shortsShelfEnabled) { all, own -> all && own }
    val subscriptionCollaborationsEnabled = boolean("subsCollaborations", true)
    val hideWatchedVideosFromSubscriptions = boolean("hideWatchedSubscriptions", false)
    val hideUnplayableVideosFromSubscriptions = boolean("hideUnplayableSubscriptions", false)
    val hideWatchedShorts = boolean("hideWatchedShorts", true)
    val countImportedAsWatched = boolean("countImportedAsWatched", false)
    val watchedThreshold: Flow<WatchedThreshold> =
        read { stored("watchedThreshold") { name -> WatchedThreshold.entries.firstOrNull { it.name == KeyValueStore.string(name) } } ?: WatchedThreshold.ALMOST_FINISHED }

    // Subscriptions: the screen.
    val subsFullWidthView = boolean("subsFullWidthView", true)
    val subsSearchOpensGlobal = boolean("subsSearchOpensGlobal", false)
    val subscriptionRefreshWhenOpened = boolean("subsRefreshWhenOpened", true)
    val subscriptionShowCheckedVideoCount = boolean("subsShowCheckedVideoCount", true)
    val subscriptionPostsChip = boolean("subsPostsChip", true)
    val subscriptionAllChip = boolean("subsAllChip", true)
    val subsSortMode = string("subsSortMode")
    suspend fun setSubsFullWidthView(enabled: Boolean) = write("subsFullWidthView", enabled)
    suspend fun setSubsSortMode(mode: String) = write("subsSortMode", mode)

    // Subscriptions: groups and pins.
    val selectedSubscriptionGroup: Flow<String?> = string("subsSelectedGroup").map { it.takeIf(String::isNotBlank) }
    suspend fun setSelectedSubscriptionGroup(groupName: String?) = write("subsSelectedGroup", groupName?.takeIf(String::isNotBlank))
    val subscriptionUngroupedEnabled = boolean("subsUngrouped", false)
    val subscriptionUngroupedPosition: Flow<Int> = read { if (KeyValueStore.has("subsUngroupedPosition")) KeyValueStore.long("subsUngroupedPosition").toInt() else -1 }
    suspend fun setSubscriptionUngroupedPosition(position: Int) = write("subsUngroupedPosition", position)
    val subscriptionHiddenGroups = stringSet("subsHiddenGroups")
    val subscriptionGroupsOutOfAll = stringSet("subsGroupsOutOfAll")

    suspend fun setSubscriptionGroupHidden(name: String, hidden: Boolean) =
        editSet("subsHiddenGroups") { if (hidden) it + name else it - name }

    suspend fun setSubscriptionGroupInAll(name: String, inAll: Boolean) =
        editSet("subsGroupsOutOfAll") { if (inAll) it - name else it + name }

    suspend fun moveSubscriptionGroupFlags(oldName: String, newName: String?) {
        for (key in listOf("subsHiddenGroups", "subsGroupsOutOfAll")) {
            editSet(key) { if (oldName in it) it - oldName + listOfNotNull(newName) else it }
        }
    }

    val subscriptionPinnedChannels = string("subsPinnedChannels")
    suspend fun setSubscriptionPinnedChannels(stored: String) = write("subsPinnedChannels", stored)

    val subscriptionShortsExcludedChannels = stringSet("subsShortsHiddenChannels")
    suspend fun setSubscriptionShortsChannelExcluded(channelId: String, excluded: Boolean) =
        editSet("subsShortsHiddenChannels") { if (excluded) it + channelId else it - channelId }

    // Automatic channel downloads, with the keys the Mac's downloads use.
    val channelAutoDownloadEnabled = boolean("channelAutoDownloadEnabled", false)
    val autoDownloadChannels = stringSet("autoDownloadChannels")
    val channelAutoDownloadShorts = boolean("channelAutoDownloadShorts", false)

    suspend fun setChannelAutoDownload(channelId: String, enabled: Boolean) =
        editSet("autoDownloadChannels") { if (enabled) it + channelId else it - channelId }

    // Notifications.
    val notificationsEnabled = boolean("notificationsEnabled", true)
    val notifNewVideosEnabled = boolean("notifNewVideosEnabled", true)
    val notifShortsEnabled = boolean("notifShortsEnabled", true)
    val inboxSource: Flow<InboxSource> =
        string("inboxSource").map { name -> InboxSource.entries.firstOrNull { it.name == name } ?: InboxSource.ALL }

    /** Where the inbox starts listing feed uploads: [initial] on first use, kept from then on. */
    suspend fun inboxFeedSince(initial: Long): Long =
        synchronized(lock) {
            if (!KeyValueStore.has("inboxFeedSince")) set("inboxFeedSince", initial)
            KeyValueStore.long("inboxFeedSince")
        }

    // Refresh bookkeeping.
    val subscriptionLastRefreshTime: Flow<Long> = read { KeyValueStore.long("subsLastRefreshTime") }
    val subscriptionLastRefreshedCount: Flow<Int> = read { KeyValueStore.long("subsLastRefreshedCount").toInt() }

    suspend fun setSubscriptionLastRefresh(timeMillis: Long, count: Int) {
        KeyValueStore.set("subsLastRefreshTime", timeMillis)
        write("subsLastRefreshedCount", count)
    }

    val subscriptionChannelSeenAt = string("subsChannelSeenAt")

    suspend fun updateSubscriptionChannelSeenAt(transform: (String) -> String) =
        synchronized(lock) { set("subsChannelSeenAt", transform(KeyValueStore.string("subsChannelSeenAt"))) }

    val subscriptionNewVideosSince: Flow<Long> = read { KeyValueStore.long("subsNewVideosSince") }

    suspend fun startSubscriptionNewVideosSince(now: Long) {
        if (!KeyValueStore.has("subsNewVideosSince")) write("subsNewVideosSince", now)
    }

    // Videos YouTube refused to play, newest first.
    val unplayableVideoIds: Flow<Set<String>> = read { unplayable().toSet() }

    suspend fun markVideoUnplayable(videoId: String) =
        synchronized(lock) {
            val current = unplayable()
            if (videoId.isNotBlank() && current.firstOrNull() != videoId) {
                set("unplayableVideoIds", (listOf(videoId) + (current - videoId)).take(MAX_UNPLAYABLE).joinToString("\n"))
            }
        }

    suspend fun clearVideoUnplayable(videoId: String) =
        synchronized(lock) {
            val current = unplayable()
            if (videoId in current) set("unplayableVideoIds", (current - videoId).joinToString("\n"))
        }

    private fun unplayable(): List<String> = KeyValueStore.string("unplayableVideoIds").split('\n').filter(String::isNotBlank)

    private fun <T : Any> stored(key: String, value: (String) -> T?): T? = if (KeyValueStore.has(key)) value(key) else null

    private fun <T> read(value: () -> T): Flow<T> = version.map { value() }.distinctUntilChanged()

    private fun boolean(key: String, default: Boolean): Flow<Boolean> = read { stored(key, KeyValueStore::boolean) ?: default }

    private fun string(key: String): Flow<String> = read { KeyValueStore.string(key) }

    private fun stringSet(key: String): Flow<Set<String>> = read { KeyValueStore.stringSet(key) }

    private fun write(key: String, value: Any?) = set(key, value)

    private fun editSet(key: String, change: (Set<String>) -> Set<String>) =
        synchronized(lock) { set(key, change(KeyValueStore.stringSet(key))) }

    companion object {
        private const val MAX_UNPLAYABLE = 500
        private val lock = Any()
        private val version = MutableStateFlow(0L)

        internal fun set(key: String, value: Any?) {
            KeyValueStore.set(key, value)
            settingsChanged()
        }

        /** Call after something outside this class changed a setting. */
        fun settingsChanged() {
            synchronized(lock) { version.value += 1 }
        }
    }
}

/** Which followed channels fill the notification inbox. */
enum class InboxSource {
    ALL,
    BELLED,
}

/** Android's music quality, which its audio picking takes. Downloads always ask for HIGH. */
enum class MusicAudioQuality { AUTO, HIGH, MEDIUM, LOW }
