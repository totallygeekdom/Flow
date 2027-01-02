package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.ContentType
import io.github.aedev.flow.data.local.Duration
import io.github.aedev.flow.data.local.SearchFeature
import io.github.aedev.flow.data.local.SearchFilter
import io.github.aedev.flow.data.local.SearchHistoryCodec
import io.github.aedev.flow.data.local.SearchHistoryItem
import io.github.aedev.flow.data.local.SearchType
import io.github.aedev.flow.data.local.SortType
import io.github.aedev.flow.data.local.UploadDate
import io.github.aedev.flow.data.local.WatchState
import io.github.aedev.flow.data.local.searchShowsShorts
import io.github.aedev.flow.data.local.withSearch
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.paging.DefaultMusicVideoSearch
import io.github.aedev.flow.data.paging.MusicVideoSearch
import io.github.aedev.flow.data.paging.SearchPageLoader
import io.github.aedev.flow.data.paging.SearchPagingSource
import io.github.aedev.flow.data.paging.SearchResultItem
import io.github.aedev.flow.data.paging.SearchShelfKind
import io.github.aedev.flow.data.paging.WatchedVideoLookup
import io.github.aedev.flow.data.recommendation.FeedExclusions
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.search.SearchSuggestionsRepository
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.pages.search.SearchCorrection
import io.github.aedev.flow.innertube.pages.search.SearchHeader
import io.github.aedev.flow.shared.compat.PagingSource
import io.github.aedev.flow.ui.components.search.recentOrMatching
import io.github.aedev.flow.utils.YouTubeLink
import io.github.aedev.flow.utils.parseYouTubeLink
import kotlin.coroutines.cancellation.CancellationException

/** Android's SearchFilter by its enum names, so Swift can build one and keep it. Unknown names fall back to "any". */
class SharedSearchFilter(
    val contentType: String,
    val duration: String,
    val uploadDate: String,
    val sortType: String,
    val features: List<String>,
    val watchState: String,
)

class SharedCorrectionRun(val text: String, val changed: Boolean)

/**
 * YouTube changed or questioned the spelling. With [showingResultsFor] the results are already for
 * [correctedQuery] and [originalQuery] can be searched as typed; without it they are for what was
 * typed and [correctedQuery] is offered.
 */
class SharedCorrection(
    val showingResultsFor: Boolean,
    val correctedQuery: String,
    val originalQuery: String?,
    val runs: List<SharedCorrectionRun>,
)

class SharedSearchChannel(
    val id: String,
    val name: String,
    val thumbnailUrl: String,
    val handle: String,
    val subscriberCount: Long,
    val videoCount: Int,
    val isVerified: Boolean,
)

/**
 * One row of the results. [kind] is "video", "channel", "playlist", or a strip: "shorts", "videos"
 * or "posts". [videos] holds a strip's videos, or a channel card's latest uploads under [title].
 */
class SharedSearchItem(
    val kind: String,
    val id: String,
    val title: String?,
    val video: SharedVideo?,
    val channel: SharedSearchChannel?,
    val playlist: SharedPlaylist?,
    val videos: List<SharedVideo>,
    val posts: List<SharedPost>,
    /** How many of a videos strip to show before "Show more"; -1 shows all. */
    val collapsedCount: Int,
)

class SharedSearchPage(
    val items: List<SharedSearchItem>,
    val continuation: String?,
    /** First page only. */
    val correction: SharedCorrection?,
    /** YouTube answered with its age check, so these are YouTube Music's videos. */
    val musicFallback: Boolean,
)

/**
 * One search, paged by Android's SearchPagingSource: its filters, the watched filter, hidden
 * creators, de-duplication and the age check's fallback. Make a new one when the query or a filter
 * changes. [shortsContentEnabled] and [shortsInSearchWhenHidden] are Android's two Shorts settings.
 */
class SharedSearchSession internal constructor(
    query: String,
    filter: SharedSearchFilter,
    exactQuery: Boolean,
    shortsContentEnabled: Boolean,
    shortsInSearchWhenHidden: Boolean,
    blockedChannelIds: List<String>,
    watchedIds: List<String>,
    loader: SearchPageLoader?,
    musicSearch: MusicVideoSearch,
) {
    constructor(
        query: String,
        filter: SharedSearchFilter,
        exactQuery: Boolean,
        shortsContentEnabled: Boolean,
        shortsInSearchWhenHidden: Boolean,
        blockedChannelIds: List<String>,
        watchedIds: List<String>,
    ) : this(
        query, filter, exactQuery, shortsContentEnabled, shortsInSearchWhenHidden,
        blockedChannelIds, watchedIds, null, DefaultMusicVideoSearch,
    )

    private var header = SearchHeader()
    private var musicFallback = false

    private val source: SearchPagingSource

    init {
        val search = filter.toFilter()
        val watched = watchedIds.toHashSet()
        val blocked = blockedChannelIds.toSet()
        source =
            SearchPagingSource(
                query = query,
                filter = search,
                exactQuery = exactQuery,
                shortsEnabled = searchShowsShorts(shortsContentEnabled, shortsInSearchWhenHidden, search.contentType),
                onHeader = { header = it },
                loadPage = loader ?: SearchPageLoader { q, params, continuation -> YouTube.videoSearch(q, params, continuation).getOrThrow() },
                watchedVideos = WatchedVideoLookup { videos -> videos.map { it.id }.filterTo(HashSet()) { it in watched } },
                musicVideoSearch = musicSearch,
                onMusicFallback = { musicFallback = true },
                // What the recommendations engine hides, when it is running, plus the Mac's own blocks.
                exclusions = {
                    val engine = runCatching { FlowNeuroEngine.feedExclusions() }.getOrDefault(FeedExclusions.NONE)
                    engine.hidingChannels(blocked)
                },
            )
    }

    /** A page of results; pass the last page's continuation for the next one. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun page(continuation: String?): SharedSearchPage =
        when (val result = source.load(PagingSource.LoadParams(continuation))) {
            is PagingSource.LoadResult.Error -> throw result.throwable
            is PagingSource.LoadResult.Page ->
                SharedSearchPage(
                    items = result.data.map(::sharedSearchItem),
                    continuation = result.nextKey,
                    correction = header.correction.takeIf { continuation == null }?.let(::sharedCorrection),
                    musicFallback = musicFallback,
                )
        }
}

/** A YouTube link typed or pasted into search: [kind] is "video", "short", "playlist", "channel" or "unsupported". */
class SharedLink(val kind: String, val id: String)

/** What a search field does with [text]: search it, or open what it links to. */
class SharedSubmission(val query: String?, val link: SharedLink?)

class SharedSuggestion(val text: String, val detail: String, val imageUrl: String)

class SharedSearchHistoryItem(
    val id: String,
    val query: String,
    val timestampMillis: Long,
    /** Null when the search ran unfiltered. */
    val filter: SharedSearchFilter?,
)

/**
 * Suggestions, and Android's search history rules over the text the Mac app keeps in its
 * preferences (the same JSON Android writes).
 */
object FlowSearch {
    private val suggestionsRepository = SearchSuggestionsRepository()

    /** Typed text as a search, or what to open when it is a YouTube link, as on Android. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun submission(text: String): SharedSubmission {
        val trimmed = text.trim()
        fun open(kind: String, id: String) = SharedSubmission(null, SharedLink(kind, id))
        suspend fun channelAt(url: String) =
            YouTube.resolveChannelId(url).getOrNull()?.let { open("channel", it) } ?: open("unsupported", "")
        return when (val link = parseYouTubeLink(trimmed)) {
            null -> SharedSubmission(trimmed, null)
            is YouTubeLink.Search -> SharedSubmission(link.query, null)
            is YouTubeLink.Video -> open("video", link.id)
            is YouTubeLink.Short -> open("short", link.id)
            is YouTubeLink.Playlist -> open("playlist", link.id)
            is YouTubeLink.Channel -> open("channel", link.id)
            is YouTubeLink.ChannelHandle -> channelAt("https://www.youtube.com/${link.handle}")
            is YouTubeLink.LegacyChannel -> channelAt(link.url)
            is YouTubeLink.Album, is YouTubeLink.Post, is YouTubeLink.VideoList -> open("unsupported", "")
        }
    }

    /** Null when the request failed, so the rows on screen should stay. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun suggestions(query: String): List<SharedSuggestion>? =
        suggestionsRepository.suggestions(query)?.map {
            SharedSuggestion(it.text, it.entity?.description.orEmpty(), it.entity?.thumbnailUrl.orEmpty())
        }

    /** The entries to show for what is [typed], newest first; all of them while nothing is. */
    fun history(
        stored: String,
        typed: String,
        autoDelete: Boolean,
        retentionDays: Int,
        nowMillis: Long,
    ): List<SharedSearchHistoryItem> {
        val cutoff = nowMillis - retentionDays * 24L * 60 * 60 * 1000
        return SearchHistoryCodec.decode(stored)
            .filter { !autoDelete || it.timestamp >= cutoff }
            .recentOrMatching(typed)
            .map(::sharedHistoryItem)
    }

    /** [stored] with this search on top. */
    fun rememberSearch(stored: String, query: String, filter: SharedSearchFilter, maxSize: Int, nowMillis: Long): String {
        if (query.isBlank()) return stored
        val kept =
            SearchHistoryCodec.decode(stored)
                .withSearch(query, SearchType.TEXT, filter.toFilter(), maxSize, nowMillis)
        return SearchHistoryCodec.encode(kept)
    }

    fun removeSearch(stored: String, id: String): String =
        SearchHistoryCodec.encode(SearchHistoryCodec.decode(stored).filterNot { it.id == id })
}

private inline fun <reified T : Enum<T>> named(name: String, default: T): T =
    enumValues<T>().firstOrNull { it.name == name } ?: default

internal fun SharedSearchFilter.toFilter() =
    SearchFilter(
        contentType = named(contentType, ContentType.ALL),
        duration = named(duration, Duration.ANY),
        uploadDate = named(uploadDate, UploadDate.ANY),
        sortType = named(sortType, SortType.RELEVANCE),
        features = features.mapNotNullTo(LinkedHashSet()) { name -> SearchFeature.entries.firstOrNull { it.name == name } },
        watchState = named(watchState, WatchState.ANY),
    )

private fun SearchFilter.shared() =
    SharedSearchFilter(contentType.name, duration.name, uploadDate.name, sortType.name, features.map { it.name }, watchState.name)

private fun sharedHistoryItem(item: SearchHistoryItem) =
    SharedSearchHistoryItem(item.id, item.query, item.timestamp, item.filters?.takeUnless { it.isDefault }?.shared())

private fun sharedCorrection(correction: SearchCorrection) =
    SharedCorrection(
        showingResultsFor = correction.kind == SearchCorrection.Kind.SHOWING_RESULTS_FOR,
        correctedQuery = correction.correctedQuery,
        originalQuery = correction.originalQuery,
        runs = correction.correctedRuns.map { SharedCorrectionRun(it.text, it.changed) },
    )

private fun sharedSearchItem(item: SearchResultItem): SharedSearchItem {
    fun row(
        kind: String,
        id: String,
        title: String? = null,
        video: Video? = null,
        channel: SharedSearchChannel? = null,
        playlist: SharedPlaylist? = null,
        videos: List<Video> = emptyList(),
        posts: List<SharedPost> = emptyList(),
        collapsed: Int = -1,
    ) = SharedSearchItem(kind, id, title, video?.let(::sharedVideo), channel, playlist, videos.map(::sharedVideo), posts, collapsed)

    return when (item) {
        is SearchResultItem.VideoResult -> row("video", item.video.id, video = item.video)
        is SearchResultItem.ChannelResult ->
            with(item.channel) {
                row(
                    "channel", id, title = item.latestTitle,
                    channel = SharedSearchChannel(id, name, thumbnailUrl, handle, subscriberCount, videoCount, isVerified),
                    videos = item.latestVideos,
                )
            }
        is SearchResultItem.PlaylistResult ->
            with(item.playlist) { row("playlist", id, playlist = SharedPlaylist(id, name, thumbnailUrl, videoCount)) }
        is SearchResultItem.ShelfResult ->
            row(
                kind =
                    when (item.kind) {
                        SearchShelfKind.SHORTS -> "shorts"
                        SearchShelfKind.VIDEOS -> "videos"
                        SearchShelfKind.POSTS -> "posts"
                    },
                id = item.id,
                title = item.title,
                videos = item.videos,
                posts = item.posts.map(::sharedPost),
                collapsed = item.collapsedItemCount ?: -1,
            )
    }
}
