package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.WatchState
import io.github.aedev.flow.data.paging.FeedTabPageLoader
import io.github.aedev.flow.data.paging.FeedTabPagingSource
import io.github.aedev.flow.data.paging.WatchedVideoLookup
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.pages.channel.ChannelFilterGroup
import io.github.aedev.flow.innertube.pages.channel.ChannelHeader
import io.github.aedev.flow.innertube.pages.channel.ChannelTabKind
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.innertube.pages.renderer.FeedItemOwner
import io.github.aedev.flow.innertube.pages.renderer.FeedShelf
import io.github.aedev.flow.innertube.pages.renderer.FeedShelfStyle
import io.github.aedev.flow.shared.compat.PagingSource
import io.github.aedev.flow.ui.screens.channel.ChannelScreenTab
import io.github.aedev.flow.ui.screens.channel.SectionTarget
import io.github.aedev.flow.ui.screens.channel.channelScreenTabs
import io.github.aedev.flow.ui.screens.channel.sectionTarget
import io.github.aedev.flow.utils.ThumbnailUrlResolver
import kotlin.coroutines.cancellation.CancellationException

class SharedChannelLink(val title: String, val displayText: String, val url: String, val iconUrl: String)

/** Android's ChannelHeader; a field YouTube didn't send is "". */
class SharedChannelHeader(
    val id: String,
    val name: String,
    val handle: String,
    val avatarUrl: String,
    val bannerUrl: String,
    val subscriberText: String,
    val videoCountText: String,
    val description: String,
    val links: List<SharedChannelLink>,
    val isVerified: Boolean,
    val joinedText: String,
    val viewsText: String,
    val countryText: String,
    val canonicalUrl: String,
)

/** One tab the channel published, or About. [kind] is Android's ChannelTabKind name, "About" for About. */
class SharedChannelTabInfo(val kind: String, val title: String, val params: String)

class SharedChannelScreen(val header: SharedChannelHeader, val tabs: List<SharedChannelTabInfo>)

/** [kind] is "video", "short", "playlist", "channel" or "post"; only that field is set. */
class SharedFeedItem(
    val kind: String,
    val id: String,
    val video: SharedVideo?,
    val playlist: SharedPlaylist?,
    val channel: SharedSearchChannel?,
    val post: SharedPost?,
)

/**
 * A shelf of a channel's Home tab. [moreTab] is the tab its arrow opens (an index into the
 * screen's tabs), [morePlaylistId] the playlist; -1 and "" when it has no arrow.
 */
class SharedChannelShelf(
    val id: String,
    val title: String,
    val subtitle: String,
    val isList: Boolean,
    val items: List<SharedFeedItem>,
    val collapsedCount: Int,
    val moreTab: Int,
    val morePlaylistId: String,
)

class SharedChannelFilterOption(val label: String, val selected: Boolean, val token: String, val params: String)

/** A tab's sort menu ([isDropdown]) or row of chips, as YouTube sent it. */
class SharedChannelFilterGroup(
    val title: String,
    val isDropdown: Boolean,
    val options: List<SharedChannelFilterOption>,
)

class SharedChannelItems(
    val items: List<SharedFeedItem>,
    val continuation: String?,
    /** Empty when this page brought no filter bar; keep the one you have. */
    val filters: List<SharedChannelFilterGroup>,
)

class SharedChannelSearch(val videos: List<SharedVideo>, val playlists: List<SharedPlaylist>)

/**
 * One tab of one channel, paged by Android's FeedTabPagingSource: its sort, the watched filter and
 * de-duplication. Make a new one when the sort or the filter changes.
 */
class SharedChannelTabSession internal constructor(
    channelId: String,
    channelName: String,
    avatarUrl: String,
    handle: String,
    kind: String,
    params: String,
    sortToken: String?,
    watchState: String,
    watchedIds: List<String>,
    hideMembersOnly: Boolean,
    loader: FeedTabPageLoader?,
) {
    constructor(
        channelId: String,
        channelName: String,
        avatarUrl: String,
        handle: String,
        kind: String,
        params: String,
        sortToken: String?,
        watchState: String,
        watchedIds: List<String>,
        hideMembersOnly: Boolean,
    ) : this(
        channelId, channelName, avatarUrl, handle, kind, params, sortToken, watchState,
        watchedIds, hideMembersOnly, null,
    )

    private var filters: List<ChannelFilterGroup> = emptyList()
    private val source: FeedTabPagingSource

    init {
        val tab = ChannelTabKind.entries.firstOrNull { it.name == kind } ?: ChannelTabKind.Unknown
        val watched = watchedIds.toHashSet()
        source =
            FeedTabPagingSource(
                browseId = channelId,
                params = params,
                kind = tab,
                sortToken = sortToken,
                owner = FeedItemOwner(channelId, channelName, avatarUrl, handle.ifEmpty { null }),
                onPageLoaded = { filters = it.filters },
                loadPage =
                    loader ?: FeedTabPageLoader { continuation, owner ->
                        if (continuation != null) {
                            YouTube.channelTabContinuation(continuation, owner, tab)
                        } else {
                            YouTube.channelTab(channelId, params, owner, tab)
                        }
                    },
                // Only videos and Shorts have a watched state.
                watchState =
                    WatchState.entries.firstOrNull { it.name == watchState }
                        ?.takeIf { tab == ChannelTabKind.Videos || tab == ChannelTabKind.Shorts || tab == ChannelTabKind.Live }
                        ?: WatchState.ANY,
                watchedVideos = WatchedVideoLookup { videos -> videos.map { it.id }.filterTo(HashSet()) { it in watched } },
                hideMembersOnly = hideMembersOnly,
            )
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun page(continuation: String?): SharedChannelItems =
        when (val result = source.load(PagingSource.LoadParams(continuation))) {
            is PagingSource.LoadResult.Error -> throw result.throwable
            is PagingSource.LoadResult.Page -> {
                val sent = filters
                filters = emptyList()
                SharedChannelItems(result.data.map(::sharedFeedItem), result.nextKey, sent.map(::sharedFilterGroup))
            }
        }
}

/** A channel's page as Android's ChannelScreen builds it. */
object FlowChannel {
    private var shelves: Pair<String, List<FeedShelf>>? = null

    /**
     * The header, with About's details, and the tabs the channel published. [showShorts] is
     * Android's Shorts tab setting.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun screen(channelId: String, showShorts: Boolean): SharedChannelScreen {
        val page = YouTube.channel(channelId).getOrThrow()
        // The landing browse is the Home tab, so showing it first costs no second request.
        page.initialTab?.takeIf { it.kind == ChannelTabKind.Home }?.let { shelves = channelId to it.sections }
        return SharedChannelScreen(
            header = sharedHeader(page.header, channelId),
            tabs =
                channelScreenTabs(page.tabs, page.header, showShorts, "About")
                    .map { SharedChannelTabInfo(if (it.isAbout) "About" else it.kind.name, it.title, it.params.orEmpty()) },
        )
    }

    /** The Home tab's shelves. [tabs] are the screen's, to say where each shelf's arrow leads. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun home(
        channelId: String,
        channelName: String,
        avatarUrl: String,
        params: String,
        tabs: List<SharedChannelTabInfo>,
        showShorts: Boolean,
    ): List<SharedChannelShelf> {
        val sections =
            shelves?.takeIf { it.first == channelId }?.second
                ?: YouTube.channelTab(channelId, params, FeedItemOwner(channelId, channelName, avatarUrl), ChannelTabKind.Home)
                    .getOrThrow()
                    .sections
        shelves = null
        val screenTabs =
            tabs.map { tab ->
                ChannelScreenTab(
                    ChannelTabKind.entries.firstOrNull { it.name == tab.kind } ?: ChannelTabKind.Unknown,
                    tab.title,
                    tab.params.ifEmpty { null },
                    tab.kind == "About",
                )
            }
        return sections.mapNotNull { shelf ->
            val items = shelf.items.filter { showShorts || it !is FeedItem.ShortItem }
            if (items.isEmpty()) return@mapNotNull null
            val target = sectionTarget(shelf, screenTabs)
            SharedChannelShelf(
                id = shelf.id,
                title = shelf.title.orEmpty(),
                subtitle = shelf.subtitle.orEmpty(),
                isList = shelf.style == FeedShelfStyle.List,
                items = items.map(::sharedFeedItem),
                collapsedCount = shelf.collapsedItemCount ?: -1,
                moreTab = (target as? SectionTarget.Tab)?.index ?: -1,
                morePlaylistId = (target as? SectionTarget.Playlist)?.playlistId.orEmpty(),
            )
        }
    }

    /** Videos and playlists of this channel matching [query]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun search(channelId: String, channelName: String, avatarUrl: String, query: String): SharedChannelSearch {
        val result = YouTube.channelSearch(channelId, channelName, avatarUrl, query).getOrThrow()
        return SharedChannelSearch(
            videos = result.videos.distinctBy { it.id }.map(::sharedVideo),
            playlists =
                result.playlists.map {
                    SharedPlaylist(it.playlist.id, it.playlist.name, it.playlist.thumbnailUrl, it.playlist.videoCount)
                },
        )
    }
}

private fun sharedHeader(header: ChannelHeader, channelId: String) =
    SharedChannelHeader(
        id = header.id.ifBlank { channelId },
        name = header.title,
        handle = header.handle.orEmpty(),
        avatarUrl = header.avatarUrl,
        bannerUrl = ThumbnailUrlResolver.resolveChannelBanner(header.bannerUrl, targetWidth = 2048).orEmpty(),
        subscriberText = header.subscriberCountText.orEmpty(),
        videoCountText = header.videoCountText.orEmpty(),
        description = header.description.orEmpty(),
        links = header.links.map { SharedChannelLink(it.title, it.displayText, it.url, it.iconUrl.orEmpty()) },
        isVerified = header.isVerified,
        joinedText = header.joinedDateText.orEmpty(),
        viewsText = header.viewCountText.orEmpty(),
        countryText = header.countryText.orEmpty(),
        canonicalUrl = header.canonicalUrl.orEmpty(),
    )

private fun sharedFilterGroup(group: ChannelFilterGroup) =
    SharedChannelFilterGroup(
        title = group.title.orEmpty(),
        isDropdown = group.isDropdown,
        options =
            group.options.map {
                SharedChannelFilterOption(it.label, it.selected, it.continuation.orEmpty(), it.params.orEmpty())
            },
    )

private fun sharedFeedItem(item: FeedItem): SharedFeedItem =
    when (item) {
        is FeedItem.VideoItem -> SharedFeedItem("video", item.video.id, sharedVideo(item.video), null, null, null)
        is FeedItem.ShortItem -> SharedFeedItem("short", item.video.id, sharedVideo(item.video), null, null, null)
        is FeedItem.PlaylistItem ->
            with(item.playlist) {
                SharedFeedItem("playlist", id, null, SharedPlaylist(id, name, thumbnailUrl, videoCount), null, null)
            }
        is FeedItem.RelatedChannelItem ->
            with(item.channel) {
                SharedFeedItem(
                    "channel", id, null, null,
                    SharedSearchChannel(id, name, thumbnailUrl, handle, subscriberCount, videoCount, isVerified), null,
                )
            }
        is FeedItem.PostItem -> SharedFeedItem("post", item.post.id, null, null, null, sharedPost(item.post))
    }
