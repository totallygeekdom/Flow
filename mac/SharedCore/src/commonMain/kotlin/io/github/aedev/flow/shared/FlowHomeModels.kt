package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.VideoHistoryEntry
import io.github.aedev.flow.data.local.WatchedThreshold
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.ui.screens.home.HomeCardOrigin
import io.github.aedev.flow.ui.screens.home.HomeUiState
import io.github.aedev.flow.ui.screens.home.chips.ChipFeed
import io.github.aedev.flow.ui.screens.home.chips.HomeChip
import io.github.aedev.flow.ui.screens.home.chips.HomeChipsState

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
    val chipsEnabled: Boolean,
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

class SharedHomeChip(val key: String, val label: String)

class SharedHomeMix(val seed: SharedVideo, val videos: List<SharedVideo>)

/** The chips above Home and, when one other than All is selected, what it shows. */
class SharedHomeChips(
    /** Just All while chips are turned off: there's no row to show then. */
    val chips: List<SharedHomeChip>,
    val selected: String,
    /** "all", "loading", "videos", "mixes", "empty" or "failed". */
    val status: String,
    val videos: List<SharedVideo>,
    val mixes: List<SharedHomeMix>,
    val isRefreshing: Boolean,
) {
    internal companion object {
        val none = SharedHomeChips(listOf(SharedHomeChip("all", "All")), "all", "all", emptyList(), emptyList(), false)
    }
}

internal fun sharedHomeChips(state: HomeChipsState): SharedHomeChips {
    val feed = state.feed
    return SharedHomeChips(
        chips = state.chips.map { SharedHomeChip(it.key, it.words()) },
        selected = state.selected,
        status =
            when {
                state.isAll -> "all"
                feed is ChipFeed.Videos -> "videos"
                feed is ChipFeed.Mixes -> "mixes"
                feed == ChipFeed.Empty -> "empty"
                feed == ChipFeed.Failed -> "failed"
                else -> "loading"
            },
        videos = (feed as? ChipFeed.Videos)?.videos.orEmpty().distinctBy { it.id }.map(::sharedVideo),
        mixes = (feed as? ChipFeed.Mixes)?.mixes.orEmpty().map { mix -> SharedHomeMix(sharedVideo(mix.seed), mix.videos.map(::sharedVideo)) },
        isRefreshing = state.isRefreshing,
    )
}

/** HomeChipRow's labels, with strings.xml's English. */
private fun HomeChip.words(): String =
    when (this) {
        HomeChip.All -> "All"
        is HomeChip.Interest -> interest.category?.let(::themeWords) ?: interest.label
        HomeChip.NewToYou -> "New to you"
        HomeChip.RecentlyUploaded -> "Recently uploaded"
        HomeChip.Mixes -> "Mixes"
        HomeChip.Live -> "Live"
        HomeChip.Watched -> "Watched"
    }

private fun themeWords(category: String): String? =
    when (category) {
        "music" -> "Music"
        "gaming" -> "Gaming"
        "sports" -> "Sports"
        "education" -> "Education"
        "news" -> "News"
        "science" -> "Science & tech"
        "comedy" -> "Comedy"
        "film" -> "Film & animation"
        "autos" -> "Cars & vehicles"
        "pets" -> "Pets & animals"
        "travel" -> "Travel"
        "howto" -> "How-to & style"
        "nonprofits" -> "Nonprofits"
        else -> null
    }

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
    val chips: SharedHomeChips,
) {
    internal companion object {
        val empty = SharedHomeState(0, emptyList(), emptyList(), emptyList(), false, false, false, true, false, null, false, 0, SharedHomeChips.none)
    }
}

internal fun sharedHomeState(
    state: HomeUiState,
    continueWatching: List<VideoHistoryEntry>,
    version: Long,
    refreshFailures: Int,
    chips: HomeChipsState,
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
        chips = sharedHomeChips(chips),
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
