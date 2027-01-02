package io.github.aedev.flow.shared

import io.github.aedev.flow.data.shorts.log.ShortsReelLog
import io.github.aedev.flow.data.local.HomeFeedCacheRepository
import io.github.aedev.flow.data.local.LikedVideoInfo
import io.github.aedev.flow.data.local.LikedVideosRepository
import io.github.aedev.flow.data.local.PlayerPreferences
import io.github.aedev.flow.data.local.PlaylistRepository
import io.github.aedev.flow.data.local.ViewHistory
import io.github.aedev.flow.data.model.ShortVideo
import io.github.aedev.flow.data.model.toShortVideo
import io.github.aedev.flow.data.model.toVideo
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.recommendation.InteractionType
import io.github.aedev.flow.data.shorts.ShortsFeedRepository
import io.github.aedev.flow.data.shorts.feed.InnerTubeShortsFeedSources
import io.github.aedev.flow.data.shorts.mergeDiscoveryCandidates
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.withContext

/**
 * Android's Shorts tab feed (ShortsFeedRepository): subscriptions, related, discovery and popular
 * reels ranked by FlowNeuro, instead of YouTube's reel sequence as it comes.
 */
object FlowShorts {
    private var repository: ShortsFeedRepository? = null

    /** The reels handed out, so later signals can name them by id. */
    private val served = HashMap<String, ShortVideo>()

    private val feed: ShortsFeedRepository get() = repository ?: error("FlowShorts.start wasn't called")

    @Throws(Throwable::class, CancellationException::class)
    suspend fun start(directory: String): Unit =
        withContext(Dispatchers.IO) {
            SharedNeuro.start(directory)
            FlowSubscriptions.start(directory)
            if (repository != null) return@withContext
            val context = Context(File(directory))
            MacHomeData.context = context
            FlowNeuroEngine.initialize(context)
            val preferences = PlayerPreferences(context)
            repository =
                ShortsFeedRepository(
                    context,
                    InnerTubeShortsFeedSources(FlowSubscriptions.feed, FlowSubscriptions.repository, preferences),
                    FlowSubscriptions.repository,
                    ViewHistory(),
                    LikedVideosRepository(),
                    PlaylistRepository(),
                    preferences,
                    HomeFeedCacheRepository.of(context),
                    FlowAiList.repository,
                    ShortsReelLog(),
                )
        }

    /** What the feed seeds itself from and hides. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun update(library: SharedHomeLibrary, savedShorts: List<SharedVideo>): Unit =
        withContext(Dispatchers.IO) {
            FlowSubscriptions.setSubscriptions(library.subscriptions.map { SharedSubscription(it.id, it.name, it.thumbnailUrl) })
            MacHomeData.history.value = library.history.map { it.androidEntry() }
            MacHomeData.liked.value =
                library.liked.map {
                    LikedVideoInfo(
                        it.id, it.title, it.thumbnailUrl, it.channelName,
                        channelId = it.channelId, durationSeconds = it.durationSeconds, likedAt = 0L,
                    )
                }
            MacHomeData.savedShorts.value = savedShorts.map { androidVideo(it) }
            library.blockedChannelIds.forEach { FlowNeuroEngine.blockChannel(it) }
        }

    /** The first reels. A feed opened less than its lifetime ago carries on where it was. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun openFeed(): List<SharedVideo> = hand(feed.openFeed(null))

    @Throws(Throwable::class, CancellationException::class)
    suspend fun nextPage(): List<SharedVideo> = hand(feed.nextPage())

    /** "Want more like this": the queue with a chain from [videoId] taking every other place after [currentIndex]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun wantMoreLikeThis(video: SharedVideo, queue: List<SharedVideo>, currentIndex: Int): List<SharedVideo> {
        val short = served[video.id] ?: androidVideo(video).toShortVideo()
        FlowNeuroEngine.onVideoInteraction(short.toVideo(), InteractionType.LIKED)
        val more = hand(feed.chainFrom(short))
        return mergeDiscoveryCandidates(queue, more, currentIndex) { it.id }
    }

    /** A reel stayed on long enough to seed what follows. */
    fun noteDwell(videoId: String) {
        served[videoId]?.let { feed.noteDwell(it) }
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun recordShown(videoId: String): Unit = feed.recordShown(videoId)

    /** Reels carry no channel until their details are read, so they're judged again then. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun isBlocked(channelId: String, title: String, channelName: String): Boolean =
        feed.isBlocked(channelId, title, channelName)

    fun evictChannel(channelId: String) {
        repository?.evictChannel(channelId)
    }

    private fun hand(reels: List<ShortVideo>): List<SharedVideo> =
        reels.map { short ->
            served[short.id] = short
            SharedVideo(
                id = short.id,
                title = short.title,
                channelName = short.channelName,
                channelId = short.channelId,
                // The sequence's poster can be a gray or white frame; this one never is.
                thumbnailUrl = "https://i.ytimg.com/vi/${short.id}/hqdefault.jpg",
                durationSeconds = (short.durationMs / 1000).toInt(),
                viewCount = short.viewCount,
                uploadDate = short.uploadDate,
                isShort = true,
                isLive = false,
                channelThumbnailUrl = short.channelThumbnailUrl,
            )
        }
}
