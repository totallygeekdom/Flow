package io.github.aedev.flow.shared

import io.github.aedev.flow.data.backup.NewPipeChannelRef
import io.github.aedev.flow.data.backup.NewPipeSubscriptionCodec
import io.github.aedev.flow.data.backup.NewPipeSubscriptionEntry
import io.github.aedev.flow.data.engagement.FeedInvalidationBus
import io.github.aedev.flow.data.innertube.RssSubscriptionService
import io.github.aedev.flow.data.innertube.SubscriptionRefreshStage
import io.github.aedev.flow.data.local.AppDatabase
import io.github.aedev.flow.data.local.ChannelSubscription
import io.github.aedev.flow.data.local.DownloadRecord
import io.github.aedev.flow.data.local.DownloadWithItems
import io.github.aedev.flow.data.local.PlayerPreferences
import io.github.aedev.flow.data.local.dao.NotificationDao
import io.github.aedev.flow.data.local.NotificationRepository
import io.github.aedev.flow.data.local.SubscriptionRepository
import io.github.aedev.flow.data.local.WatchProgressStore
import io.github.aedev.flow.data.local.dao.CacheDao
import io.github.aedev.flow.data.local.dao.SubscriptionGroupDao
import io.github.aedev.flow.data.local.dao.WatchHistoryDao
import io.github.aedev.flow.data.local.dao.WatchProgress
import io.github.aedev.flow.data.local.entity.SubscriptionGroupEntity
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.FeedExclusions
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.shorts.ChannelReelIndex
import io.github.aedev.flow.data.shorts.spreadChannels
import io.github.aedev.flow.data.shorts.queue.SubscriptionDeepShortsLoader
import io.github.aedev.flow.data.model.toVideo
import io.github.aedev.flow.data.subscriptions.ChannelCollabIndex
import io.github.aedev.flow.data.subscriptions.ChannelRssClient
import io.github.aedev.flow.data.subscriptions.ChannelUploadsClient
import io.github.aedev.flow.data.subscriptions.PostsChannel
import io.github.aedev.flow.data.subscriptions.SubscriptionFeedRepository
import io.github.aedev.flow.data.subscriptions.SubscriptionLengthTopUp
import io.github.aedev.flow.data.subscriptions.SubscriptionPostsRepository
import io.github.aedev.flow.data.subscriptions.SubscriptionWatchedVideos
import io.github.aedev.flow.data.subscriptions.markChannelSeen
import io.github.aedev.flow.notification.SubscriptionInbox
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.Log
import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.shared.compat.viewModelScope
import io.github.aedev.flow.ui.screens.subscriptions.SubscriptionSortMode
import io.github.aedev.flow.ui.screens.subscriptions.SubscriptionsUiState
import io.github.aedev.flow.ui.screens.subscriptions.SubscriptionsViewModel
import io.github.aedev.flow.ui.screens.subscriptions.buildSubscriptionFailureReport
import io.github.aedev.flow.ui.screens.subscriptions.isUngrouped
import io.github.aedev.flow.ui.screens.subscriptions.quickAccessChannels
import io.github.aedev.flow.ui.screens.subscriptions.sortSubscriptions
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.utils.PerformanceDispatcher
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** Android keeps fifteen channels in Quick access (SubscriptionsFeedEffects.kt). */
private const val QUICK_ACCESS_LIMIT = 15

/** SubscriptionPostsPagingSource.CHANNELS_PER_PAGE. */
private const val POSTS_CHANNELS_PER_ROUND = 8

/** BackupRepository.importNewPipe's limit. */
private const val NEWPIPE_LOOKUPS = 5

class SharedSubscription(val id: String, val name: String, val thumbnailUrl: String)

/** A history entry: where the viewer stopped in [videoId]. */
class SharedWatch(
    val videoId: String,
    val channelId: String,
    val positionMs: Long,
    val durationMs: Long,
    val watchedAtMs: Long,
    val isShort: Boolean,
)

/** A feed row: the video, when it was (or will be) published, and whether it is yet to start. */
class SharedFeedVideo(
    val video: SharedVideo,
    val publishedAtMs: Long,
    /** An upcoming premiere or stream. */
    val isUpcoming: Boolean,
)

class SharedSubscribedChannel(
    val id: String,
    val name: String,
    val thumbnailUrl: String,
    val hasNewUploads: Boolean,
    val isPinned: Boolean,
    val hidesShorts: Boolean,
)

/** A group. [isUngrouped] marks the built-in one holding the channels in no group. */
class SharedSubscriptionGroup(
    val name: String,
    val channelIds: List<String>,
    val isUngrouped: Boolean,
    val isHidden: Boolean,
    val isInAll: Boolean,
)

/** Everything the Subscriptions screen draws. A new one is sent on every change. */
class SharedSubscriptionsState(
    /** Every subscription, in the chosen sort order. */
    val channels: List<SharedSubscribedChannel>,
    /** Pinned channels first, then the rest, fifteen in all unless more are pinned. */
    val quickAccess: List<SharedSubscribedChannel>,
    val pinnedCount: Int,
    val videos: List<SharedFeedVideo>,
    val shorts: List<SharedFeedVideo>,
    /** Changes only when [videos] or [shorts] do. */
    val feedVersion: Int,
    val chips: List<SharedSubscriptionGroup>,
    /** The rows of Manage groups. */
    val groups: List<SharedSubscriptionGroup>,
    val selectedChip: String?,
    val showsAllChip: Boolean,
    val showsPostsChip: Boolean,
    val showsShortsShelf: Boolean,
    val isFullWidthView: Boolean,
    val sortMode: String,
    val isLoading: Boolean,
    /** True while the counter is for the Shorts-and-live checks rather than the RSS pass. */
    val isChecking: Boolean,
    val processedChannels: Int,
    val totalChannels: Int,
    val lastRefreshText: String?,
    val lastRefreshVideoCount: Int,
    val showsVideoCount: Boolean,
    val failedChannelNames: List<String>,
    val hasHeldVideos: Boolean,
    val refreshesWhenOpened: Boolean,
    /** The channels the Posts view reads under the selected chip; null for every one. */
    val postsScope: List<String>?,
)

/** One round of the Posts view: eight channels' recent posts, newest first. */
class SharedPostsRound(
    val posts: List<SharedPost>,
    /** The round to ask for next, or -1 after the last. */
    val nextRound: Int,
    /** True when none of the round's channels could be read. */
    val allFailed: Boolean,
)

class SharedSubscriptionsObserver internal constructor(private val job: Job) {
    fun cancel() = job.cancel()
}

class SharedNewPipeExport(val json: String, val skipped: Int)

/** A page of older subscription Shorts; [exhausted] once every channel has been walked. */
class SharedOlderShorts(val shorts: List<SharedFeedVideo>, val exhausted: Boolean)

/**
 * Android's Subscriptions screen, for the Mac app: its SubscriptionsViewModel over its feed
 * repository. The app hands over the subscriptions, history and blocks, watches the state, and
 * passes taps on. Call [start] once, first.
 */
object FlowSubscriptions {
    private val groupsFormat = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val groupList = ListSerializer(SubscriptionGroupEntity.serializer())

    private class Engine(directory: String) {
        val context = Context(File(directory))
        val preferences = PlayerPreferences(context)
        val cacheDao = CacheDao(File(context.filesDir, "subscription_feed.json"))
        val database = AppDatabase(cacheDao)
        val groupDao = SubscriptionGroupDao(File(context.filesDir, "subscription_groups.json"))
        val history = WatchHistoryDao()
        val repository =
            SubscriptionRepository(
                File(context.filesDir, "subscription_fetched.json"),
                File(context.filesDir, "subscription_checks.json"),
                cacheDao,
            )
        val inbox = NotificationRepository(NotificationDao(File(context.filesDir, "notifications.json")))
        val reelIndex = ChannelReelIndex()
        val rss = ChannelRssClient()
        val uploads = ChannelUploadsClient()
        val feed =
            SubscriptionFeedRepository(
                repository,
                RssSubscriptionService(rss, reelIndex, uploads),
                cacheDao,
                database,
                preferences,
                ChannelCollabIndex(),
                groupDao,
                SubscriptionInbox(inbox, preferences, repository),
                SubscriptionLengthTopUp(uploads),
            )
        val check = SubscriptionCheck(repository, feed, rss, reelIndex, preferences, inbox)
        val posts = SubscriptionPostsRepository(repository, feed)
        val blocked = MutableStateFlow(emptySet<String>())
        var postsChannels = emptyList<PostsChannel>()
        var deepShorts: SubscriptionDeepShortsLoader? = null
        val watched = SubscriptionWatchedVideos(WatchProgressStore(history), preferences, database)

        suspend fun exclusions(): FeedExclusions {
            val engine =
                try {
                    FlowNeuroEngine.feedExclusions()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    // FlowNeuro isn't started yet; the app's own blocks still apply.
                    FeedExclusions.NONE
                }
            return engine.hidingChannels(blocked.value)
        }

        val model =
            SubscriptionsViewModel(
                repository,
                feed,
                preferences,
                groupDao,
                watched,
                ::exclusions,
                history,
            )
    }

    private var started: Engine? = null

    /** A test's stand-in for the RSS requests. */
    internal fun fakeFeeds(transport: (suspend (url: String) -> Pair<Int, String>)?) {
        engine.rss.transport = transport
    }
    private val engine: Engine get() = started ?: error("FlowSubscriptions.start wasn't called")

    /** What Home reads the followed channels and their uploads from. */
    internal val repository get() = engine.repository
    internal val feed get() = engine.feed

    /** Keeps the feed and groups under [directory]. */
    fun start(directory: String) {
        if (started == null) started = Engine(directory)
    }

    /** A test's way to start over, as the app does when it is relaunched. */
    internal fun restart(directory: String) {
        started = Engine(directory)
    }

    /** The app's subscriptions, newest first. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun setSubscriptions(channels: List<SharedSubscription>) {
        engine.repository.replace(channels.map { ChannelSubscription(it.id, it.name, it.thumbnailUrl) })
    }

    fun setHistory(watched: List<SharedWatch>) {
        engine.history.replace(
            watched.map { WatchProgress(it.videoId, it.positionMs, it.durationMs, it.watchedAtMs, isShort = it.isShort) },
            watched.associate { it.videoId to it.channelId },
        )
    }

    fun setDownloaded(videoIds: List<String>) {
        engine.database.downloadDao().replace(videoIds.map { DownloadWithItems(DownloadRecord(it)) })
    }

    fun setBlockedChannels(channelIds: List<String>) {
        val blocked = channelIds.toSet()
        if (engine.blocked.value == blocked) return
        engine.blocked.value = blocked
        FeedInvalidationBus.emit(FeedInvalidationBus.Event.ChannelBlocked(channelIds.lastOrNull().orEmpty(), ""))
    }

    /** Channels whose Shorts stay out of the feed. */
    fun setShortsHiddenChannels(channelIds: List<String>) {
        PlayerPreferences.set("subsShortsHiddenChannels", channelIds.toSet())
    }

    /** Videos the app found YouTube won't play. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun addUnplayable(videoIds: List<String>) {
        videoIds.forEach { engine.preferences.markVideoUnplayable(it) }
    }

    /** Videos the app has since played, so they aren't hidden any more. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun removeUnplayable(videoIds: List<String>) {
        videoIds.forEach { engine.preferences.clearVideoUnplayable(it) }
    }

    /**
     * What the Shorts player plays after a tap on the shelf, as Android's SubscriptionShortsLoader
     * builds it: every stored reel not watched or hidden, newest first, with no channel twice in a
     * row for long. [startVideoId] is always among them.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortsQueue(startVideoId: String): List<SharedFeedVideo> {
        val engine = engine
        val excluded = engine.preferences.subscriptionShortsExcludedChannels.first()
        val watched = engine.watched.shortIds.first()
        val hidden = engine.exclusions()
        val reels =
            engine.feed
                .observeFeed()
                .first()
                .filter {
                    it.id == startVideoId ||
                        (it.isShort && it.channelId !in excluded && !hidden.hides(it) && it.id !in watched)
                }.sortedByDescending { it.timestamp }
        return spreadChannels(reels, Video::channelId).map(::feedVideo)
    }

    /**
     * Android's SubscriptionDeepShortsLoader: older reels from the subscribed channels' own Shorts
     * tabs, for when the shelf's queue runs out. [restart] begins a new walk for a new queue.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun olderShorts(restart: Boolean): SharedOlderShorts {
        val engine = engine
        if (restart) engine.deepShorts = null
        val loader =
            engine.deepShorts ?: SubscriptionDeepShortsLoader(
                subscriptionFeedRepository = engine.feed,
                subscriptionRepository = engine.repository,
                playerPreferences = engine.preferences,
                watchedVideos = engine.watched,
                exclusions = { engine.exclusions() },
            ).also { engine.deepShorts = it }
        val page = loader.more(null)
        return SharedOlderShorts(page.items.map { feedVideo(it.toVideo()) }, page.exhausted)
    }

    /**
     * Android's SubscriptionPostsPagingSource: the subscribed channels in [scope], most active
     * first, eight to a round. Start at round 0.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun postsRound(scope: List<String>?, round: Int): SharedPostsRound {
        val engine = engine
        if (round == 0) engine.postsChannels = engine.posts.channels(scope?.toSet(), engine.exclusions())
        val batch = engine.postsChannels.drop(round * POSTS_CHANNELS_PER_ROUND).take(POSTS_CHANNELS_PER_ROUND)
        if (batch.isEmpty()) return SharedPostsRound(emptyList(), nextRound = -1, allFailed = false)
        val result = engine.posts.recentPosts(batch)
        val more = (round + 1) * POSTS_CHANNELS_PER_ROUND < engine.postsChannels.size
        return SharedPostsRound(
            posts = result.posts.map { sharedPost(it.post.copy(authorChannelId = it.channelId)) },
            nextRound = if (more) round + 1 else -1,
            allFailed = result.allFailed,
        )
    }

    /** So the next round 0 fetches every channel again. */
    fun forgetCachedPosts() = engine.posts.invalidate()

    /**
     * The YouTube channels in a NewPipe subscription export, their ids, names and pictures looked up
     * as Android's BackupRepository.importNewPipe does. Adding them to the library is the app's job.
     * [onProgress] is told how many have been looked up, on a background thread.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun readNewPipeExport(json: String, onProgress: (done: Int, total: Int) -> Unit): List<SharedSubscription> {
        val entries = NewPipeSubscriptionCodec.decode(json).getOrThrow()
        onProgress(0, entries.size)
        val lookups = Semaphore(NEWPIPE_LOOKUPS)
        val count = Mutex()
        var done = 0
        val channels =
            coroutineScope {
                entries
                    .map { entry ->
                        async(PerformanceDispatcher.networkIO) {
                            lookups.withPermit {
                                resolve(entry).also { count.withLock { onProgress(++done, entries.size) } }
                            }
                        }
                    }.awaitAll()
                    .filterNotNull()
                    .distinctBy { it.id }
            }
        val names = channels.map { it.name }.filter(String::isNotEmpty)
        if (names.isNotEmpty()) {
            try {
                FlowNeuroEngine.bootstrapFromSubscriptions(names)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w("NewPipeImport", "FlowNeuro didn't learn from the import: ${e.message}")
            }
        }
        return channels
    }

    // Backups.

    /** Android's NewPipe export of [channels]; channels with no id NewPipe can open are counted as skipped. */
    fun exportNewPipe(channels: List<SharedSubscription>, appVersion: String, appVersionInt: Int): SharedNewPipeExport {
        val export =
            NewPipeSubscriptionCodec.encode(
                channels.map { ChannelSubscription(it.id, it.name, it.thumbnailUrl) },
                appVersion,
                appVersionInt,
            )
        return SharedNewPipeExport(export.json, export.skipped)
    }

    /** The subscription groups as a backup lists them, in Android's order. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun groupsJson(): String = groupsFormat.encodeToString(groupList, engine.groupDao.getAllGroupsOnce())

    /**
     * Restores a backup's `subscriptionGroups` as Android's importData does: a group with the same
     * name is overwritten and the others stay. With [replace], only the backup's groups remain.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun restoreGroups(json: String, replace: Boolean) {
        val groups = groupsFormat.decodeFromString(groupList, json)
        val dao = engine.groupDao
        if (replace) dao.getAllGroupsOnce().forEach { dao.deleteGroup(it.name) }
        dao.insertAll(groups)
    }

    /** A handle that doesn't resolve is kept as `@handle`; a /user/ or /c/ link that doesn't is dropped. */
    private suspend fun resolve(entry: NewPipeSubscriptionEntry): SharedSubscription? {
        val channelId =
            when (val ref = entry.ref) {
                is NewPipeChannelRef.Id -> ref.channelId
                is NewPipeChannelRef.Handle -> YouTube.resolveChannelId(ref.url).getOrElse { "@${ref.handle}" }
                is NewPipeChannelRef.Legacy -> YouTube.resolveChannelId(ref.url).getOrNull() ?: return null
            }
        val header = if (channelId.startsWith("UC")) YouTube.channelLanding(channelId).getOrNull()?.header else null
        return SharedSubscription(
            id = channelId,
            name = entry.name.ifBlank { header?.title.orEmpty() }.ifBlank { channelId },
            thumbnailUrl = header?.avatarUrl.orEmpty(),
        )
    }

    /** Call after the app changed one of the settings in UserDefaults. */
    fun settingsChanged() = PlayerPreferences.settingsChanged()

    /** Calls [onChange] with the current state and then on every change, on a background thread. */
    fun observe(onChange: (SharedSubscriptionsState) -> Unit): SharedSubscriptionsObserver {
        val model = engine.model
        val converter = Converter()
        return SharedSubscriptionsObserver(
            model.viewModelScope.launch {
                model.uiState.map(converter::convert).distinctUntilChanged().collect { onChange(it) }
            },
        )
    }

    /** The screen appeared, or three minutes passed on it. */
    fun screenShown() = act {
        ensureStarted()
        refreshIfStaleOrMissedUploads()
    }

    /** The screen's first load without a stale check, for Home and for "Refresh on launch". */
    fun load() = act { ensureStarted() }

    /** Fetches what is due (every channel with [force]) and returns when it is stored. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun refreshNow(force: Boolean) {
        load()
        val plan = engine.feed.planAllRefresh(force)
        engine.feed.refresh(plan).collect()
    }

    /** The stored feed without the Shorts, for Home, newest first. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun storedVideos(): List<SharedFeedVideo> {
        val stored = engine.feed.observeFeed().first()
        val exclusions = engine.exclusions()
        return stored.filter { !it.isShort && !it.isUpcoming && !exclusions.hides(it) }.map(::feedVideo)
    }

    fun refresh() = act { refreshFeed() }

    fun pullToRefresh() = act { pullToRefresh() }

    fun showNewVideos() = act { showNewVideos() }

    fun retryFailedChannels() = act { retryFailedChannels() }

    fun dismissFailedChannels() = act { dismissFailedChannels() }

    fun selectGroup(name: String?) = act { selectGroup(name) }

    fun togglePin(channelId: String) = act { togglePin(channelId) }

    /** The pins one list shows, in their new order. */
    fun setPinnedOrder(channelIds: List<String>) = act { setPinnedOrder(channelIds) }

    fun toggleViewMode() = act { toggleViewMode() }

    fun setSortMode(mode: String) = act { setSortMode(SubscriptionSortMode.fromStorage(mode)) }

    /** The rows on screen, so their missing lengths get looked up. */
    fun setVisibleVideos(videoIds: List<String>) = act { updateVisibleVideoIds(videoIds.toSet()) }

    /** The viewer opened [channelId]'s page, which clears its new-upload dot. */
    fun channelOpened(channelId: String) {
        val engine = engine
        engine.model.viewModelScope.launch {
            val subscribed = engine.repository.getAllSubscriptions().first().mapTo(HashSet()) { it.channelId }
            if (channelId in subscribed) {
                engine.preferences.updateSubscriptionChannelSeenAt { markChannelSeen(it, channelId, System.currentTimeMillis(), subscribed) }
            }
        }
    }

    fun createGroup(name: String, channelIds: List<String>, inAll: Boolean) = act { createGroup(name, channelIds, inAll) }

    fun updateGroup(oldName: String, newName: String, channelIds: List<String>, inAll: Boolean) =
        act { updateGroup(oldName, newName, channelIds, inAll) }

    fun deleteGroup(name: String) = act { deleteGroup(name) }

    fun setGroupHidden(name: String, hidden: Boolean) = act { setGroupHidden(name, hidden) }

    fun setGroupOrder(names: List<String>) = act { setGroupOrder(names) }

    /** The text "Copy logs" puts on the clipboard. */
    fun failureReport(deviceInfo: String): String {
        val state = engine.model.uiState.value
        return buildSubscriptionFailureReport(
            deviceInfo = deviceInfo,
            failedChannelNames = state.failedChannelNames,
            failedChannelIds = state.failedChannelIds,
            failedChannelReasons = state.failedChannelReasons,
            sessionLogs = Log.recentLines().joinToString("\n"),
        )
    }

    // Notifications: Android's inbox, bell and new-upload check.

    /** Calls [onChange] with the notifications list and the bells, then on every change. */
    fun observeNotifications(onChange: (SharedNotificationsState) -> Unit): SharedSubscriptionsObserver {
        val engine = engine
        return SharedSubscriptionsObserver(
            engine.model.viewModelScope.launch {
                combine(engine.inbox.allNotifications, engine.repository.getAllSubscriptions()) { rows, channels ->
                    SharedNotificationsState(
                        items = rows.map(::sharedNotification),
                        unreadCount = rows.count { !it.isRead },
                        belledChannelIds = channels.filter { it.isNotificationEnabled }.map { it.channelId },
                    )
                }.collect { onChange(it) }
            },
        )
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun setChannelBell(channelId: String, enabled: Boolean) {
        engine.repository.updateNotificationState(channelId, enabled)
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun markNotificationsRead() = engine.inbox.markAllAsRead()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun deleteNotifications(rows: List<SharedNotification>) = engine.inbox.deleteNotifications(rows.map { it.row() })

    /** Puts deleted rows back, as read. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun restoreNotifications(rows: List<SharedNotification>) =
        engine.inbox.restoreNotifications(rows.map { it.row().copy(isRead = true) })

    @Throws(Throwable::class, CancellationException::class)
    suspend fun clearNotifications() = engine.inbox.clearAll()

    /** The feed's copy of a notification's video, which has its channel and length. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun notificationVideo(videoId: String): SharedFeedVideo? = engine.feed.cachedVideo(videoId)?.let(::feedVideo)

    /**
     * Android's background subscription check: polls the channels with the bell on (and those set
     * to download on their own). [startText] formats a stream's or premiere's start time.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun checkForNewUploads(startText: (Long) -> String): SharedCheckResult =
        engine.check.run().shared(startText)

    private fun act(block: SubscriptionsViewModel.() -> Unit) {
        val model = engine.model
        model.viewModelScope.launch { model.block() }
    }

    internal fun feedVideo(video: Video) =
        SharedFeedVideo(
            video = sharedVideo(video),
            publishedAtMs = video.timestamp,
            isUpcoming = video.isUpcoming || video.isScheduledLive,
        )

    /** Turns the screen's state into what Swift draws, rebuilding the long lists only when they change. */
    private class Converter {
        private var videos: List<Video>? = null
        private var shorts: List<Video>? = null
        private var sharedVideos = emptyList<SharedFeedVideo>()
        private var sharedShorts = emptyList<SharedFeedVideo>()
        private var version = 0
        private var last: Pair<List<Any?>, SharedSubscriptionsState>? = null

        fun convert(state: SubscriptionsUiState): SharedSubscriptionsState {
            if (state.recentVideos != videos || state.shorts != shorts) {
                videos = state.recentVideos
                shorts = state.shorts
                sharedVideos = state.recentVideos.map(::feedVideo)
                sharedShorts = state.shorts.map(::feedVideo)
                version++
            }
            // An unchanged state must give back the same object, so it isn't sent again.
            val key = listOf<Any?>(state.copy(recentVideos = emptyList(), shorts = emptyList(), selectedChannelId = null), version)
            last?.let { (lastKey, converted) -> if (lastKey == key) return converted }

            val pinned = state.pinnedChannelIds.toSet()
            val sorted = sortSubscriptions(state.subscribedChannels, state.sortMode, state.recentVideos, state.channelWatchCounts)
            val row = quickAccessChannels(sorted, state.pinnedChannelIds, QUICK_ACCESS_LIMIT)
            val channels =
                sorted.associate {
                    it.id to
                        SharedSubscribedChannel(
                            id = it.id,
                            name = it.name,
                            thumbnailUrl = it.thumbnailUrl,
                            hasNewUploads = it.id in state.newUploadChannelIds,
                            isPinned = it.id in pinned,
                            hidesShorts = it.id in state.excludedShortsChannelIds,
                        )
                }
            val chips = state.groupChips()

            fun groups(list: List<io.github.aedev.flow.data.model.SubscriptionGroup>) =
                list.map {
                    SharedSubscriptionGroup(
                        name = it.name,
                        channelIds = it.channelIds,
                        isUngrouped = it.isUngrouped(),
                        isHidden = it.name in state.hiddenGroups,
                        isInAll = it.name !in state.groupsOutOfAll,
                    )
                }

            return SharedSubscriptionsState(
                channels = channels.values.toList(),
                quickAccess = row.channels.mapNotNull { channels[it.id] },
                pinnedCount = row.pinnedCount,
                videos = sharedVideos,
                shorts = sharedShorts,
                feedVersion = version,
                chips = groups(chips),
                groups = groups(state.managedGroups()),
                selectedChip = state.selectedChip(chips),
                showsAllChip = state.allChipShown(chips),
                showsPostsChip = state.showPostsChip,
                showsShortsShelf = state.isShortsShelfEnabled,
                isFullWidthView = state.isFullWidthView,
                sortMode = state.sortMode.name,
                isLoading = state.isLoading,
                isChecking = state.refreshStage == SubscriptionRefreshStage.CHECKS,
                processedChannels = state.refreshProcessedChannels,
                totalChannels = state.refreshTotalChannels,
                lastRefreshText = state.lastRefreshText,
                lastRefreshVideoCount = state.lastRefreshVideoCount,
                showsVideoCount = state.showLastRefreshVideoCount,
                failedChannelNames = state.failedChannelNames,
                hasHeldVideos = state.hasHeldVideos,
                refreshesWhenOpened = state.refreshWhenOpened,
                postsScope = state.selectedGroupScope()?.toList(),
            ).also { last = key to it }
        }
    }
}
