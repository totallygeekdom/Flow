package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.VideoHistoryEntry
import io.github.aedev.flow.data.local.WatchedThreshold
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.ui.screens.home.HomeCardOrigin
import io.github.aedev.flow.ui.screens.home.HomeUiState

// What crosses between the Swift app and FlowHome. Kotlin's default arguments don't reach
// Swift, so there are none here.

/** A video with the time it belongs to: uploaded for a feed row, in epoch milliseconds (0 unknown). */
class SharedDatedVideo(val video: SharedVideo, val timestampMillis: Long)

class SharedHistoryEntry(
    val video: SharedVideo,
    val positionMillis: Long,
    val durationMillis: Long,
    val watchedAtMillis: Long,
)

class SharedHomeLibrary(
    val subscriptions: List<SharedChannel>,
    /** The Subscriptions page's loaded rows. */
    val feed: List<SharedDatedVideo>,
    val history: List<SharedHistoryEntry>,
    val liked: List<SharedVideo>,
    val dislikedIds: List<String>,
    /** Videos in the viewer's own playlists and Watch Later. */
    val playlistVideos: List<SharedVideo>,
    val blockedChannelIds: List<String>,
)

/** Android's Home settings. [watchedThreshold] is Android's enum name, such as ALMOST_FINISHED. */
class SharedHomeSettings(
    val region: String,
    val subscriptionsOnHome: Boolean,
    val shortsShelf: Boolean,
    val hideWatched: Boolean,
    val watchedThreshold: String,
    val continueWatching: Boolean,
    val hideWatchedShorts: Boolean,
) {
    internal fun toMac() =
        MacHomeSettings(
            region = region,
            subscriptionsOnHome = subscriptionsOnHome,
            shortsShelf = shortsShelf,
            hideWatched = hideWatched,
            watchedThreshold =
                WatchedThreshold.entries.firstOrNull { it.name == watchedThreshold } ?: WatchedThreshold.ALMOST_FINISHED,
            continueWatching = continueWatching,
            hideWatchedShorts = hideWatchedShorts,
        )
}

class SharedHomeCard(
    val video: SharedVideo,
    /** Android says this under the title of a channel memory card. */
    val fromChannelMemory: Boolean,
    /** Why the card is on Home, Android's "Details" lines. */
    val why: String,
)

class SharedHomeState(
    val version: Long,
    val cards: List<SharedHomeCard>,
    val shorts: List<SharedVideo>,
    /** Ids of started videos, newest first, for the Continue watching row. */
    val continueWatchingIds: List<String>,
    val isLoading: Boolean,
    val isLoadingMore: Boolean,
    val isRefreshing: Boolean,
    val hasMorePages: Boolean,
    val loadMoreFailed: Boolean,
    val error: String?,
    /** A newer feed is waiting behind last visit's cards: show the New videos button. */
    val hasNewVideos: Boolean,
    /** Counts refreshes that failed while the old feed stayed up. */
    val refreshFailures: Int,
) {
    internal companion object {
        val empty = SharedHomeState(0, emptyList(), emptyList(), emptyList(), false, false, false, true, false, null, false, 0)
    }
}

internal fun sharedHomeState(
    state: HomeUiState,
    continueWatching: List<VideoHistoryEntry>,
    version: Long,
    refreshFailures: Int,
): SharedHomeState =
    SharedHomeState(
        version = version,
        cards =
            state.videos.distinctBy { it.id }.map {
                val origin = state.origins[it.id]
                SharedHomeCard(
                    video = sharedVideo(it),
                    fromChannelMemory = origin?.kind == HomeCardOrigin.Kind.CHANNEL_MEMORY,
                    why = origin?.words().orEmpty(),
                )
            },
        shorts = state.shorts.distinctBy { it.id }.map(::sharedVideo),
        continueWatchingIds = continueWatching.map { it.videoId },
        isLoading = state.isLoading,
        isLoadingMore = state.isLoadingMore,
        isRefreshing = state.isRefreshing,
        hasMorePages = state.hasMorePages,
        loadMoreFailed = state.loadMoreFailed,
        error = state.error,
        hasNewVideos = state.pendingFeed != null,
        refreshFailures = refreshFailures,
    )

/** HomeCardOrigin's `explanation`, with strings.xml's English. */
private fun HomeCardOrigin.words(): String {
    val reason =
        when (kind) {
            HomeCardOrigin.Kind.SUBSCRIPTION -> "From a channel you follow"
            HomeCardOrigin.Kind.RELATED -> detail?.let { "Related to $it" } ?: "Related to a video you watched"
            HomeCardOrigin.Kind.SEARCH -> detail?.let { "From a search for $it" } ?: "From a search for your interests"
            HomeCardOrigin.Kind.CHANNEL_MEMORY -> "From a channel you often watch"
            HomeCardOrigin.Kind.NEIGHBOUR -> detail?.let { "A channel like $it" } ?: "A channel like the ones you follow"
        }
    val joined =
        when (entry) {
            HomeCardOrigin.Entry.FIRST_PAGE -> "On the first page"
            HomeCardOrigin.Entry.LATER -> "Added after the first page"
            HomeCardOrigin.Entry.KEPT -> "Kept from your last visit"
            null -> null
        }
    return listOfNotNull(reason, joined).joinToString("\n")
}

internal fun SharedDatedVideo.androidVideo(): Video {
    val base = androidVideo(video)
    // Home drops a card with no upload text as undatable; a dated feed row is not.
    return base.copy(timestamp = timestampMillis, uploadDate = base.uploadDate.ifBlank { if (timestampMillis > 0) "recent" else "" })
}

internal fun SharedHistoryEntry.androidEntry() =
    VideoHistoryEntry(
        videoId = video.id,
        position = positionMillis,
        duration = durationMillis,
        timestamp = watchedAtMillis,
        title = video.title,
        thumbnailUrl = video.thumbnailUrl,
        channelName = video.channelName,
        channelId = video.channelId,
        isShort = video.isShort,
    )
