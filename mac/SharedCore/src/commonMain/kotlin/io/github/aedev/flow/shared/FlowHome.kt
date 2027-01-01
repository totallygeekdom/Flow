package io.github.aedev.flow.shared

import io.github.aedev.flow.data.recommendation.NeuroLengthBand
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.engagement.HiddenPositions
import io.github.aedev.flow.data.feed.FeedPrefetchQueue
import io.github.aedev.flow.data.local.HomeFeedCacheRepository
import io.github.aedev.flow.data.local.LikedVideoInfo
import io.github.aedev.flow.data.local.LikedVideosRepository
import io.github.aedev.flow.data.local.PlayerPreferences
import io.github.aedev.flow.data.local.PlaylistRepository
import io.github.aedev.flow.data.local.SubscriptionRepository
import io.github.aedev.flow.data.local.VideoHistoryEntry
import io.github.aedev.flow.data.local.ViewHistory
import io.github.aedev.flow.data.local.WatchedThreshold
import io.github.aedev.flow.data.local.dao.VideoDao
import io.github.aedev.flow.data.local.dao.WatchProgress
import io.github.aedev.flow.data.recommendation.ChannelMemoryRepository
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.recommendation.LiveTitlePlay
import io.github.aedev.flow.data.recommendation.NeighbourChannel
import io.github.aedev.flow.data.recommendation.NeighbourChannelsRepository
import io.github.aedev.flow.data.recommendation.NeuroNeighbourStore
import io.github.aedev.flow.data.recommendation.featuresAnyChannel
import io.github.aedev.flow.data.repository.YouTubeRepository
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.data.subscriptions.ChannelUploadsClient
import io.github.aedev.flow.data.subscriptions.HomeSubscriptionUploads
import io.github.aedev.flow.data.subscriptions.SubscriptionFeedRepository
import io.github.aedev.flow.platform.memory.DeviceTier
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.SavedStateHandle
import io.github.aedev.flow.ui.screens.home.HOME_PREFETCH_AHEAD_VIDEO_COUNT
import io.github.aedev.flow.ui.screens.home.HOME_PREFETCH_TRIGGER_REMAINING_VIDEOS
import io.github.aedev.flow.ui.screens.home.HomeCardOrigin
import io.github.aedev.flow.ui.screens.home.HomeChannelEnricher
import io.github.aedev.flow.ui.screens.home.HomeFeedCache
import io.github.aedev.flow.ui.screens.home.HomeFeedLoader
import io.github.aedev.flow.ui.screens.home.HomeFeedSession
import io.github.aedev.flow.ui.screens.home.HomeFeedSources
import io.github.aedev.flow.ui.screens.home.HomeFirstRound
import io.github.aedev.flow.ui.screens.home.HomeLaneYieldRecorder
import io.github.aedev.flow.ui.screens.home.HomeLateMerges
import io.github.aedev.flow.ui.screens.home.HomeLoadMore
import io.github.aedev.flow.ui.screens.home.HomeLoadMorePages
import io.github.aedev.flow.ui.screens.home.HomeLoadMoreSources
import io.github.aedev.flow.ui.screens.home.HomeRestedSearches
import io.github.aedev.flow.ui.screens.home.HomeSearchPages
import io.github.aedev.flow.ui.screens.home.HomeSnapshotRecorder
import io.github.aedev.flow.ui.screens.home.HomeUiState
import io.github.aedev.flow.ui.screens.home.HomeWave2Discovery
import io.github.aedev.flow.ui.screens.home.chips.ChipFeed
import io.github.aedev.flow.ui.screens.home.chips.ChipFeedContext
import io.github.aedev.flow.ui.screens.home.chips.HomeChip
import io.github.aedev.flow.ui.screens.home.chips.HomeChipFeeds
import io.github.aedev.flow.ui.screens.home.chips.HomeChipsState
import io.github.aedev.flow.ui.screens.home.feedImpressionIds
import io.github.aedev.flow.ui.screens.home.feedWithPendingAppended
import io.github.aedev.flow.ui.screens.home.feedWithPendingApplied
import io.github.aedev.flow.ui.screens.home.filterHomeHistory
import io.github.aedev.flow.ui.screens.home.filterWatched
import io.github.aedev.flow.ui.screens.home.nearsEndOfFeed
import io.github.aedev.flow.ui.screens.home.saveLastFeed
import io.github.aedev.flow.utils.PerformanceDispatcher
import io.github.aedev.flow.utils.RegionCatalog
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Android's Home for the Mac app. The loading, mixing and load-more are Android's own classes;
 * this is the part HomeViewModel does around them. Swift passes in its library, tells Home what
 * the viewer sees and does, and reads states with [nextState].
 */
/** A channel listed next to several of yours; [pointerNames] are those of yours. */
class SharedNeighbourChannel(val id: String, val name: String, val pointerNames: List<String>)

object FlowHome {
    private val published = MutableStateFlow(SharedHomeState.empty)
    private var home: MacHome? = null
    private val dispatcher get() = PerformanceDispatcher.networkIO

    /** Loads the brain and Home's stores under [directory], the same one SharedNeuro uses. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun start(directory: String): Unit =
        withContext(dispatcher) {
            SharedNeuro.start(directory)
            // Does nothing when the app has already started it with its own folder.
            FlowSubscriptions.start(directory)
            if (home != null) return@withContext
            val context = Context(File(directory))
            MacHomeData.context = context
            FlowNeuroEngine.initialize(context)
            home = MacHome(context, published)
        }

    /** Your taste's "Channels you keep watching": unfollowed channels whose uploads Home brings in. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun rememberedChannels(): List<SharedTasteChannel> =
        withContext(dispatcher) {
            home?.channelMemory?.remembered().orEmpty().map { SharedTasteChannel(it.channelId, it.name, it.score) }
        }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun forgetChannel(channelId: String): Unit = withContext(dispatcher) { home?.channelMemory?.forget(channelId); Unit }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun clearChannelMemory(): Unit = withContext(dispatcher) { home?.channelMemory?.clear(); Unit }

    /** Discover channels' "Channels like yours", from what is already stored. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun neighbourChannels(): List<SharedNeighbourChannel> =
        withContext(dispatcher) {
            home?.provenNeighbours().orEmpty().map { SharedNeighbourChannel(it.channelId, it.name, it.pointerNames) }
        }

    /** What Android clears beside the brain when Your taste resets the video profile. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun clearNeighbours(): Unit = withContext(dispatcher) { home?.clearNeighbours(); Unit }

    /** A fresh copy of what Android's Home reads from its databases and settings. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun update(library: SharedHomeLibrary, settings: SharedHomeSettings): Unit =
        onHome { it.apply(library, settings) }

    /** Home is on screen. The first time this loads the feed. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun show(): Unit = onHome { it.show() }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun hide(): Unit = onHome { it.hide() }

    /** The viewer's refresh. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun refresh(): Unit = onHome { it.refresh() }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun showNewVideos(): Unit = onHome { it.settlePending(append = false) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun retryLoadMore(): Unit = onHome { it.loadMore.retryLoadMore() }

    /** [lastVisibleIndex] is the last card of the feed on screen; load-more follows it. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun viewportChanged(lastVisibleIndex: Int): Unit = onHome { it.viewportChanged(lastVisibleIndex) }

    /** Feed cards that have been at least half on screen for a second. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun cardsSeen(ids: List<String>): Unit = onHome { it.cardsSeen(ids) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortsSeen(ids: List<String>): Unit = onHome { it.shortsSeen(ids) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun opened(videoId: String): Unit = onHome { it.opened(videoId) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun notInterested(videoId: String, channelId: String): Unit = onHome { it.notInterested(videoId, channelId) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun markedWatched(videoId: String): Unit = onHome { it.markedWatched(videoId) }

    /** Undo of "Not interested" or a watched mark: the card goes back where it was. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun restored(videoId: String): Unit = onHome { it.restored(videoId) }

    /** The country codes of Android's "Content region" picker. */
    fun regionCodes(): List<String> = RegionCatalog.codes

    /** A channel was blocked or unsubscribed. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun dropChannel(channelId: String): Unit = onHome { it.dropChannel(channelId) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun selectChip(key: String): Unit = onHome { it.selectChip(key) }

    /** Refresh while a chip is selected reloads that chip alone. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun refreshChip(): Unit = onHome { it.chipFeeds.refreshSelected() }

    /** A card of a chip's feed came on screen: fill in what it lacks. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun chipCardShown(videoId: String): Unit = onHome { it.chipCardShown(videoId) }

    /** Waits for a state newer than [after] (a [SharedHomeState.version]). */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun nextState(after: Long): SharedHomeState = published.first { it.version > after }

    private suspend fun onHome(action: suspend (MacHome) -> Unit) =
        withContext(dispatcher) { action(home ?: error("FlowHome.start wasn't called")) }
}

private const val LIVE_BACKFILL_ROWS = 800

/** The body of HomeViewModel (ui/screens/home/HomeViewModel.kt); mirror upstream changes to it here. */
private class MacHome(context: Context, private val published: MutableStateFlow<SharedHomeState>) {
    private val scope = engineScope("Home", PerformanceDispatcher.networkIO)
    private val repository = YouTubeRepository()
    // The Subscriptions screen's own list and stored feed, as on Android.
    private val subscriptionRepository: SubscriptionRepository = FlowSubscriptions.repository
    private val subscriptionFeedRepository: SubscriptionFeedRepository = FlowSubscriptions.feed
    private val preferences = PlayerPreferences(context)
    private val cache = HomeFeedCacheRepository.of(context)
    private val viewHistory = ViewHistory()
    private val likedVideos = LikedVideosRepository()
    private val uploadsClient = ChannelUploadsClient()
    private val neighbourStore = NeuroNeighbourStore(context)
    val channelMemory = ChannelMemoryRepository(viewHistory, likedVideos, subscriptionRepository, uploadsClient)
    private val neighbourChannels = NeighbourChannelsRepository(neighbourStore, uploadsClient)
    private val laneYield = HomeLaneYieldRecorder(neighbourStore, preferences)
    private val engine = FlowNeuroEngine.getInstance(context).also { it.aiListMatcher = FlowAiList::matcher }

    private val session =
        HomeFeedSession(
            subscriptionRepository = subscriptionRepository,
            playerPreferences = preferences,
            searchPages = HomeSearchPages({ query, continuation -> repository.searchVideoPage(query, continuation) }),
        )
    private val uiState = session.uiState
    private val continueWatching = MutableStateFlow<List<VideoHistoryEntry>>(emptyList())
    private val feedSources =
        HomeFeedSources(repository, cache, viewHistory, likedVideos, PlaylistRepository(), engine)
    private val enricher = HomeChannelEnricher(repository, session)
    private val firstRound = HomeFirstRound.forHeap(isSmallHeap = false)
    private val wave2 = HomeWave2Discovery(scope, session, cache, firstRound.discoveryRound)
    private val lateMerges =
        HomeLateMerges(
            scope = scope,
            session = session,
            subscriptionRepository = subscriptionRepository,
            subscriptionFeedRepository = subscriptionFeedRepository,
            homeSubscriptionUploads = HomeSubscriptionUploads(uploadsClient, preferences, DeviceTier()),
            channelMemory = channelMemory,
            neighbourChannels = neighbourChannels,
            feedSources = feedSources,
            persistentHomeFeedCache = cache,
        )
    private var refreshFailures = 0
    val chipFeeds =
        HomeChipFeeds(
            repository = repository,
            feedSources = feedSources,
            subscriptionFeed = subscriptionFeedRepository,
            subscriptions = subscriptionRepository,
            channelMemory = channelMemory,
            viewHistory = viewHistory,
            likedVideos = likedVideos,
            videoStats = FlowRecap.recorder(context),
            homeFeedCache = cache,
            videoDao = VideoDao(),
        )
    private var chipsEnabled = true
    private val loader =
        HomeFeedLoader(
            scope = scope,
            session = session,
            appContext = context,
            repository = repository,
            subscriptionRepository = subscriptionRepository,
            subscriptionFeedRepository = subscriptionFeedRepository,
            playerPreferences = preferences,
            feedSources = feedSources,
            persistentHomeFeedCache = cache,
            channelMemory = channelMemory,
            neighbourChannels = neighbourChannels,
            laneYield = laneYield,
            recentPlays = {
                viewHistory
                    .getRecentVideoHistory(LIVE_BACKFILL_ROWS, includeShorts = false)
                    .filter { it.duration > 0 }
                    .map { LiveTitlePlay(it.videoId, it.title, it.timestamp) }
            },
            recentLengths = {
                viewHistory.getRecentTimedVideoHistory(NeuroLengthBand.HISTORY_ROWS).map {
                    NeuroLengthBand.Play((it.duration / 1000).toInt(), (it.position / 1000).toInt())
                }
            },
            chipFeeds = chipFeeds,
            snapshotRecorder = HomeSnapshotRecorder(),
            enricher = enricher,
            wave2 = wave2,
            lateMerges = lateMerges,
            firstRound = firstRound,
            onRefreshFailed = {
                refreshFailures++
                publish()
            },
        )
    val loadMore: HomeLoadMore =
        FeedPrefetchQueue(HOME_PREFETCH_AHEAD_VIDEO_COUNT, HOME_PREFETCH_TRIGGER_REMAINING_VIDEOS).let { queue ->
            HomeLoadMore(
                scope = scope,
                session = session,
                homePrefetchQueue = queue,
                pages =
                    HomeLoadMorePages(
                        session = session,
                        homePrefetchQueue = queue,
                        sources = HomeLoadMoreSources(session, feedSources, cache, channelMemory),
                        enricher = enricher,
                        playerPreferences = preferences,
                        persistentHomeFeedCache = cache,
                    ),
                wave2 = wave2,
            )
        }

    suspend fun provenNeighbours(): List<NeighbourChannel> =
        neighbourChannels.proven(subscriptionRepository.getAllSubscriptions().first().associate { it.channelId to it.channelName })

    suspend fun clearNeighbours() = neighbourChannels.clear()

    private val restedSearches = HomeRestedSearches(session.searchPages::forget, FlowNeuroEngine::setQueryStale)
    private val shownNeighbourCards = HashSet<String>()
    private val hiddenVideos = HiddenPositions()
    private val hiddenShorts = HiddenPositions()
    private val hidden = HashMap<String, Video>()
    private var shown = false
    private var settings: SharedHomeSettings? = null
    private var blocked = emptySet<String>()
    private var version = 0L

    init {
        scope.launch { enricher.enrichLandedChannels() }
        chipFeeds.attach(
            scope = scope,
            savedState = SavedStateHandle(),
            context = ChipFeedContext(session::cacheFilters, session::feedExclusions) { session.watchedVideoIds.value },
        )
        scope.launch { combine(uiState, continueWatching, chipFeeds.state) { _, _, _ -> }.collect { publish() } }
    }

    private fun publish() {
        val chips = if (chipsEnabled) chipFeeds.state.value else HomeChipsState(chips = listOf(HomeChip.All))
        published.value = sharedHomeState(uiState.value, continueWatching.value, ++version, refreshFailures, chips)
    }

    suspend fun apply(library: SharedHomeLibrary, new: SharedHomeSettings) {
        val old = settings
        settings = new
        MacHomeData.settings.value = new.toMac()
        // Android asks YouTube for the chosen region's content, everywhere.
        YouTube.locale = YouTube.locale.copy(gl = new.region)
        FlowSubscriptions.setSubscriptions(library.subscriptions.map { SharedSubscription(it.id, it.name, it.thumbnailUrl) })
        // Normally stored already; this only adds uploads the store hasn't seen.
        subscriptionFeedRepository.mergeChannelTabUploads(library.feed.map { it.androidVideo() })
        val history = library.history.map { it.androidEntry() }
        MacHomeData.history.value = history
        MacHomeData.liked.value =
            library.liked.map {
                LikedVideoInfo(
                    it.id, it.title, it.thumbnailUrl, it.channelName,
                    channelId = it.channelId, durationSeconds = it.durationSeconds, likedAt = 0L,
                )
            }
        MacHomeData.disliked.value = library.dislikedIds.toHashSet()
        MacHomeData.playlistVideos.value = library.playlistVideos.map { androidVideo(it) }

        // Android keeps blocked channels in the brain, where every ranking sees them.
        val nowBlocked = library.blockedChannelIds.toHashSet()
        (nowBlocked - blocked).forEach { engine.blockChannel(it) }
        (blocked - nowBlocked).forEach { engine.unblockChannel(it) }
        blocked = nowBlocked

        applyHistory(history)

        // Turning chips off drops the selection too, so a chip's feed stops loading behind the main one.
        chipsEnabled = new.chipsEnabled
        if (!new.chipsEnabled && !chipFeeds.state.value.isAll) chipFeeds.select(HomeChip.All.key)
        // Which chips there are depends on the library.
        if (old == null) chipFeeds.refreshChips()
        publish()

        if (old != null) {
            if (!new.shortsShelf && old.shortsShelf) uiState.update { it.copy(shorts = emptyList()) }
            val reload =
                old.subscriptionsOnHome != new.subscriptionsOnHome ||
                    (new.shortsShelf && !old.shortsShelf && uiState.value.shorts.isEmpty())
            if (reload && shown) reload()
        }
    }

    private suspend fun applyHistory(history: List<VideoHistoryEntry>) {
        val current = MacHomeData.settings.value
        val result =
            filterHomeHistory(
                history = history.map { WatchProgress(it.videoId, it.position, it.duration, it.timestamp, isShort = it.isShort) },
                hideWatchedVideos = current.hideWatched,
                watchedThreshold = current.watchedThreshold,
                continueWatchingEnabled = current.continueWatching,
                hideWatchedShorts = current.hideWatchedShorts,
            )
        val byId = history.associateBy { it.videoId }
        session.watchedVideoIds.value = result.hiddenFromFeedIds
        session.watchedShortIds.value = result.watchedShortIds
        continueWatching.value = result.continueWatchingIds.mapNotNull(byId::get)
        uiState.update { state ->
            val videos = state.videos.filterWatched(result.hiddenFromFeedIds)
            val shorts = state.shorts.filterWatched(result.watchedShortIds)
            if (videos != state.videos || shorts != state.shorts) HomeFeedCache.update(videos, shorts)
            state.copy(videos = videos, shorts = shorts)
        }
    }

    fun selectChip(key: String) = chipFeeds.select(key)

    fun chipCardShown(videoId: String) {
        val feed = chipFeeds.state.value.feed as? ChipFeed.Videos ?: return
        feed.videos.firstOrNull { it.id == videoId }?.let(chipFeeds::enrichVisible)
    }

    fun show() {
        if (!shown) {
            shown = true
            loader.hydratePersistentHomeFeed()
            loader.loadFlowFeed(forceRefresh = true)
        }
        loadMore.onVisible()
    }

    fun hide() {
        loadMore.onHidden()
        wave2.cancel()
        lateMerges.cancelSavedInterest()
        uiState.update { it.copy(isLoadingMore = false) }
    }

    fun refresh() {
        if (uiState.value.pendingFeed != null) {
            settlePending(append = false)
            return
        }
        session.cachedOnScreenIds = null
        if (loader.isLoadRunning) {
            uiState.update { it.copy(isRefreshing = true) }
            return
        }
        reload()
    }

    private fun reload() {
        session.cachedOnScreenIds = null
        uiState.update { it.copy(pendingFeed = null) }
        loadMore.resetHomePrefetch()
        wave2.cancel()
        HomeFeedCache.clear()
        uiState.update { it.copy(isRefreshing = true) }
        loader.loadFlowFeed(forceRefresh = true)
        loadMore.onVisible()
    }

    fun settlePending(append: Boolean) {
        val cachedIds = session.cachedOnScreenIds.orEmpty()
        var settled = false
        uiState.update { state ->
            val pending = state.pendingFeed ?: return@update state
            val videos =
                if (append) {
                    feedWithPendingAppended(state.videos, pending.videos)
                } else {
                    feedWithPendingApplied(state.videos, cachedIds, pending.videos)
                }.filterWatched(session.watchedVideoIds.value)
            settled = true
            state.copy(videos = videos, shorts = pending.shorts, origins = state.origins + pending.origins, pendingFeed = null)
        }
        session.cachedOnScreenIds = null
        if (!settled) return
        val state = uiState.value
        HomeFeedCache.update(state.videos, state.shorts)
        scope.launch { cache.saveLastFeed(state.videos, state.origins) }
    }

    fun viewportChanged(lastVisibleIndex: Int) {
        session.lastVisibleVideoIndex = lastVisibleIndex
        val state = uiState.value
        if (state.pendingFeed != null) {
            if (nearsEndOfFeed(lastVisibleIndex, state.videos.size)) settlePending(append = true)
            return
        }
        loadMore.onViewportChanged(state, lastVisibleIndex)
    }

    fun cardsSeen(keys: List<String>) {
        val state = uiState.value
        val ids = feedImpressionIds(keys, state.videos.mapTo(HashSet()) { it.id })
        if (ids.isEmpty()) return
        scope.launch { FlowNeuroEngine.recordFeedImpressions(ids) }
        scope.launch {
            laneYield.noteShown(ids, state.origins) { asked -> FlowNeuroEngine.liveTiers(state.videos.filter { it.id in asked }) }
        }
        val neighbourIds =
            ids
                .filter { state.origins[it]?.kind == HomeCardOrigin.Kind.NEIGHBOUR && shownNeighbourCards.add(it) }
                .mapNotNull { id -> state.videos.firstOrNull { it.id == id }?.channelId }
        if (neighbourIds.isNotEmpty()) scope.launch { neighbourChannels.noteShown(neighbourIds) }
    }

    fun shortsSeen(keys: List<String>) {
        val ids = feedImpressionIds(keys, uiState.value.shorts.mapTo(HashSet()) { it.id })
        if (ids.isNotEmpty()) scope.launch { FlowNeuroEngine.recordFeedImpressions(ids) }
    }

    fun opened(videoId: String) {
        val origin = uiState.value.origins[videoId] ?: return
        scope.launch { laneYield.noteOpened(videoId, origin) }
    }

    suspend fun notInterested(videoId: String, channelId: String) {
        val origin = uiState.value.origins[videoId]
        scope.launch { restedSearches.onTurnedDown(videoId, origin) }
        session.subsBacklog = session.subsBacklog.filter { it.id != videoId && it.channelId != channelId }
        hideVideo(videoId)
    }

    suspend fun markedWatched(videoId: String) = hideVideo(videoId)

    private suspend fun hideVideo(videoId: String) {
        HomeFeedCache.filterOut(videoId = videoId)
        cache.deleteVideo(videoId)
        val state = uiState.value
        (state.videos + state.shorts).firstOrNull { it.id == videoId }?.let { hidden[videoId] = it }
        uiState.update { current ->
            current.copy(videos = hiddenVideos.hide(current.videos, videoId), shorts = hiddenShorts.hide(current.shorts, videoId))
        }
    }

    suspend fun restored(videoId: String) {
        restedSearches.onRestored(videoId)
        val video = hidden.remove(videoId) ?: return
        uiState.update { current ->
            current.copy(videos = hiddenVideos.restore(current.videos, video), shorts = hiddenShorts.restore(current.shorts, video))
        }
    }

    suspend fun dropChannel(channelId: String) {
        HomeFeedCache.filterOut(channelId = channelId)
        session.subsBacklog = session.subsBacklog.filter { it.channelId != channelId }
        cache.deleteChannel(channelId)
        uiState.update { state ->
            state.copy(
                videos = state.videos.filterNot { it.featuresAnyChannel(setOf(channelId)) },
                shorts = state.shorts.filterNot { it.featuresAnyChannel(setOf(channelId)) },
            )
        }
    }
}
