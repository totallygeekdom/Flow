package io.github.aedev.flow.shared

import io.github.aedev.flow.data.contentfilter.isMembersOnly
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.pages.channel.ChannelTabContent
import io.github.aedev.flow.innertube.pages.channel.ChannelTabKind
import io.github.aedev.flow.innertube.pages.explore.ExploreDestination
import io.github.aedev.flow.innertube.pages.explore.ExploreSectionKind
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.innertube.pages.renderer.FeedItemOwner
import io.github.aedev.flow.innertube.pages.renderer.FeedShelf
import io.github.aedev.flow.innertube.pages.renderer.videoOrNull
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.flow.lastOrNull

/** The Explore tabs, in the Android app's order (CATEGORY_TABS). */
enum class SharedExploreCategory(internal val destination: ExploreDestination) {
    LIVE(ExploreDestination.LIVE),
    GAMING(ExploreDestination.GAMING),
    MUSIC(ExploreDestination.MUSIC),
    NEWS(ExploreDestination.NEWS),
    SPORTS(ExploreDestination.SPORTS),
    LEARNING(ExploreDestination.LEARNING),
    FASHION(ExploreDestination.FASHION),
    PODCASTS(ExploreDestination.PODCASTS),
    SHOPPING(ExploreDestination.SHOPPING),
    ORIGINALS(ExploreDestination.ORIGINALS),
    COURSES(ExploreDestination.COURSES),
    ;

    /** YouTube doesn't offer this page in every country, so trying again changes nothing. */
    val isRegional: Boolean get() = destination.isRegional
}

/** One of a category's own tabs (News has several); [params] loads it. */
class SharedExploreTab(val title: String, val params: String?, val selected: Boolean)

/**
 * One Explore page. A landing page fills [shelves]; Gaming, a shelf's "see all" and the Music
 * chart fill [videos] instead. [continuation] pages [videos] through [FlowExplore.more].
 */
class SharedExplorePage(
    val title: String?,
    val shelves: List<SharedShelf>,
    val videos: List<SharedVideo>,
    val continuation: String?,
    val tabs: List<SharedExploreTab> = emptyList(),
)

/** A row of videos on a landing page; [moreParams] opens its "see all" grid. */
class SharedShelf(val title: String, val videos: List<SharedVideo>, val moreParams: String?)

/** Android's Explore (ui/screens/categories), minus the screen. */
object FlowExplore {
    /** A category's first page, shaped the way that category is on Android. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun page(category: SharedExploreCategory, params: String? = null): SharedExplorePage {
        val destination = category.destination
        return when (destination.kind) {
            ExploreSectionKind.CHART -> {
                val chart = YouTube.musicVideoChart(YouTube.locale.gl).getOrThrow()
                SharedExplorePage(chart.title.ifBlank { null }, emptyList(), chart.entries.map(::sharedVideo), null)
            }
            ExploreSectionKind.GRID -> grid(destination.browseId, destination.params.orEmpty())
            ExploreSectionKind.SHELVES -> {
                val page = YouTube.exploreDestination(destination.browseId, params ?: destination.params).lastOrNull()
                SharedExplorePage(
                    title = page?.title,
                    shelves = page?.shelves.orEmpty().mapNotNull(::sharedShelf),
                    videos = emptyList(),
                    continuation = null,
                    tabs =
                        if (destination.hasSubTabs) {
                            page?.tabs.orEmpty().map { SharedExploreTab(it.title, it.params, it.selected) }
                        } else {
                            emptyList()
                        },
                )
            }
        }
    }

    /** A shelf's "see all": the category's videos browsed with the shelf's params. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun seeAll(category: SharedExploreCategory, moreParams: String): SharedExplorePage =
        grid(category.destination.browseId, moreParams)

    /** The next page of a grid, from [SharedExplorePage.continuation]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun more(continuation: String): SharedExplorePage =
        YouTube.channelTabContinuation(continuation, FeedItemOwner(), ChannelTabKind.Videos).getOrThrow().toExplorePage()

    private suspend fun grid(browseId: String, params: String): SharedExplorePage =
        YouTube.channelTab(browseId, params, FeedItemOwner(id = browseId), ChannelTabKind.Videos).getOrThrow().toExplorePage()
}

/** Explore leaves out members-only videos when the setting says so, as on Android. */
private fun List<FeedItem>.withoutHidden(): List<FeedItem> =
    if (KeyValueStore.boolean("hideMembersOnly")) filterNot(FeedItem::isMembersOnly) else this

private fun sharedShelf(shelf: FeedShelf): SharedShelf? {
    val videos = shelf.items.withoutHidden().mapNotNull(FeedItem::videoOrNull).map(::sharedVideo)
    if (videos.isEmpty()) return null
    return SharedShelf(shelf.title.orEmpty(), videos, shelf.moreParams)
}

private fun ChannelTabContent.toExplorePage() =
    SharedExplorePage(
        title = null,
        shelves = emptyList(),
        videos = (items + sections.flatMap { it.items }).withoutHidden().mapNotNull(FeedItem::videoOrNull).map(::sharedVideo),
        continuation = continuation,
    )
