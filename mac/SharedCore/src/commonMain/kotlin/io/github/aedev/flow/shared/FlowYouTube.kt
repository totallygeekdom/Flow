package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Comment
import io.github.aedev.flow.data.model.RichTextTarget
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.response.ChatReplaySeed
import io.github.aedev.flow.innertube.models.response.VideoChaptersParser
import io.github.aedev.flow.innertube.models.response.VideoHeatmapParser
import io.github.aedev.flow.innertube.models.response.WatchMetadataResponse
import io.github.aedev.flow.innertube.pages.VideoCommentsSection
import io.github.aedev.flow.innertube.pages.WatchRelatedEntry
import io.github.aedev.flow.innertube.pages.WatchRelatedResults
import io.github.aedev.flow.innertube.pages.YouTubeCountParser
import io.github.aedev.flow.innertube.pages.channel.ChannelTabContent
import io.github.aedev.flow.innertube.pages.channel.ChannelTabKind
import io.github.aedev.flow.innertube.pages.parseYouTubeViewCount
import io.github.aedev.flow.innertube.pages.relatedContinuationResults
import io.github.aedev.flow.innertube.pages.renderer.CommunityCommentsPage
import io.github.aedev.flow.innertube.pages.renderer.CommunityPost
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.innertube.pages.renderer.FeedItemOwner
import io.github.aedev.flow.innertube.pages.renderer.PostAttachment
import io.github.aedev.flow.innertube.pages.renderer.videoOrNull
import io.github.aedev.flow.innertube.pages.search.SearchSection
import io.github.aedev.flow.innertube.pages.search.resultVideos
import io.github.aedev.flow.innertube.pages.toVideoDescriptionPage
import io.github.aedev.flow.innertube.pages.watchUpNextVideoId
import io.github.aedev.flow.innertube.pages.toWatchPageHeader
import io.github.aedev.flow.innertube.pages.watchRelatedResults
import io.github.aedev.flow.ui.components.shared.DescriptionBlock
import io.github.aedev.flow.ui.components.shared.descriptionBlocks
import io.github.aedev.flow.utils.ThumbnailUrlResolver
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** data/comments/CommentsPager.kt. */
private const val OLDEST_PAGE_LIMIT = 25

/**
 * What the Mac app calls. Swift sees each function as `async throws` and gets plain
 * value types back, so the Android models never leak into the SwiftUI code.
 */
object FlowYouTube {
    /**
     * A search's results, or the next page of one when [continuation] is set: videos and
     * Shorts, plus the channels and playlists YouTube ranks among them.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun searchVideos(query: String, continuation: String?, params: String?): SharedVideoPage {
        val page = YouTube.videoSearch(query, params = params, continuation = continuation).getOrThrow()
        // Channels and playlists can sit in a results row or in a strip of suggestions; take both.
        val items =
            page.sections.flatMap {
                when (it) {
                    is SearchSection.Result -> listOf(it.item)
                    is SearchSection.Strip -> it.shelf.items
                }
            }
        return SharedVideoPage(
            // A filtered search (Type: Shorts) can put its videos in strips rather than result rows.
            videos = page.resultVideos().ifEmpty { items.mapNotNull(FeedItem::videoOrNull) }.map(::sharedVideo),
            continuation = page.continuation,
            filterGroups =
                page.header.filterGroups.map { group ->
                    SharedFilterGroup(
                        group.title,
                        // An option with no token is the default (or the one in force): empty params clears the filter.
                        group.options.map { SharedFilterOption(it.label, it.selected, it.params.orEmpty()) },
                    )
                },
            channels =
                items.filterIsInstance<FeedItem.RelatedChannelItem>().map {
                    SharedChannel(it.channel.id, it.channel.name, it.channel.thumbnailUrl, it.channel.subscriberCount)
                },
            playlists =
                items.filterIsInstance<FeedItem.PlaylistItem>().map {
                    SharedPlaylist(it.playlist.id, it.playlist.name, it.playlist.thumbnailUrl, it.playlist.videoCount)
                },
        )
    }

    /** Completions for what's been typed so far. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun suggestions(query: String): List<String> =
        YouTube.videoSearchSuggestions(query).getOrThrow().map { it.text }

    /**
     * What sits beside a video on its watch page: the related lane, and where its comments
     * load from. Both come from the one `next` response, like on Android.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun watchNext(videoId: String): SharedWatchNext {
        val json = YouTube.watchNextJson(videoId).getOrThrow()
        val related = json.watchRelatedResults(YouTube.locale.hl)
        val section = YouTube.commentsSection(json)
        val page = runCatching { json.toVideoDescriptionPage(videoId) }.getOrNull()
        val upNext = json.watchUpNextVideoId()
        return SharedWatchNext(
            songs =
                page?.music?.songs.orEmpty().map { song ->
                    SharedSong(
                        song.title,
                        song.artist,
                        song.album.orEmpty(),
                        song.thumbnailUrl.orEmpty(),
                        (song.target as? RichTextTarget.Video)?.videoId.orEmpty(),
                    )
                },
            songsTitle = page?.music?.title.orEmpty(),
            videoCards =
                page?.description?.descriptionBlocks(videoId).orEmpty().filterIsInstance<DescriptionBlock.VideoCard>().map {
                    SharedVideoCard(it.videoId, it.startSeconds ?: 0, it.title)
                },
            disclosureTitle = page?.disclosure?.title.orEmpty(),
            disclosureText =
                listOfNotNull(page?.disclosure?.header, page?.disclosure?.body?.text).joinToString("\n"),
            // Android's upNextFirst: YouTube's own next pick leads, and autoplay follows it.
            related =
                related
                    .laneVideos()
                    .filter { it.id != videoId }
                    .sortedByDescending { it.id == upNext }
                    .map(::sharedVideo)
                    .withoutAiChannels(),
            shelves = related.shelves(videoId, offset = 0),
            hashtags = hashtags(json, videoId),
            relatedContinuation = related.continuation,
            commentsToken = (section as? VideoCommentsSection.Open)?.token,
            commentsTurnedOff = section is VideoCommentsSection.TurnedOff,
            chapters = VideoChaptersParser.parse(json).map { SharedChapter(it.title, it.startTimeSeconds, it.thumbnailUrl) },
            likeCount = watchPageLikeCount(json),
            subscriberText = watchPageSubscribers(json),
            liveChatToken = ChatReplaySeed.liveToken(json),
            chatReplayToken = ChatReplaySeed.token(json),
            heatmap = sharedHeatmap(json),
        )
    }

    /** The like count the watch page shows, or null: YouTube often sends none. */
    private fun watchPageLikeCount(json: JsonElement): Long? =
        runCatching {
            val page = watchPageJson.decodeFromJsonElement(WatchMetadataResponse.serializer(), json)
            YouTubeCountParser.parse(page.likeCountText(), YouTube.locale.hl)
        }.getOrNull()

    /** "248K subscribers" as the watch page words it, or null. */
    private fun watchPageSubscribers(json: JsonElement): String? =
        runCatching {
            watchPageJson.decodeFromJsonElement(WatchMetadataResponse.serializer(), json).subscriberCountText()
        }.getOrNull()?.takeIf { it.isNotBlank() }

    private val watchPageJson = Json { ignoreUnknownKeys = true }

    /** The channels of a collaboration video; one or none for any other video. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun videoCollaborators(videoId: String): List<SharedCollaborator> =
        YouTube.videoCollaborators(videoId).getOrThrow().map {
            SharedCollaborator(it.name, it.channelId, it.thumbnailUrl, it.subscriberCountText)
        }

    /** More of the related lane, from [SharedWatchNext.relatedContinuation]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun moreRelated(continuation: String): SharedVideoPage {
        val related = YouTube.relatedContinuationJson(continuation).getOrThrow().relatedContinuationResults(YouTube.locale.hl)
        return SharedVideoPage(related.laneVideos().map(::sharedVideo).withoutAiChannels(), related.continuation, shelves = related.shelves("", offset = 0))
    }

    /** A page of comments, from a watch page's comments token or a page's continuation. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun comments(token: String): SharedCommentPage {
        val page = YouTube.comments(token, ownVideoId = null).getOrThrow()
        return SharedCommentPage(
            page.comments.map(::sharedComment),
            page.continuation,
            page.totalText,
            page.sortOptions.map { SharedCommentSort(it.title, it.token) },
        )
    }

    /** A video's comments oldest first: Newest read to its end, or as far as Android goes. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun videoCommentsOldest(newestToken: String, reel: Boolean): SharedOldestComments {
        val read = readComments(newestToken, OLDEST_PAGE_LIMIT, reel)
        val (pinned, rest) = read.first.partition { it.isPinned }
        return SharedOldestComments((pinned + rest.asReversed()).map(::sharedComment), capped = read.second)
    }

    /** Up to [limit] pages, and whether more were left unread. */
    private suspend fun readComments(token: String, limit: Int, reel: Boolean): Pair<List<Comment>, Boolean> {
        var comments = emptyList<Comment>()
        var continuation: String? = token
        var pages = 0
        while (continuation != null && pages < limit) {
            val result =
                if (reel) {
                    YouTube.reelComments(continuation, ownVideoId = null)
                } else {
                    YouTube.comments(continuation, ownVideoId = null)
                }
            // A failure after the first page still shows what was read.
            val page = result.getOrNull() ?: if (pages == 0) result.getOrThrow() else break
            comments = (comments + page.comments).distinctBy { it.id }
            continuation = page.continuation
            pages++
            if (page.comments.isEmpty()) continuation = null
        }
        return comments to (continuation != null)
    }

    /**
     * The Shorts feed, or its next stretch when [continuation] is set. YouTube's sequence names
     * each Short and its poster frame only; [shortDetails] fills in the rest for one Short.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortsFeed(continuation: String?): SharedVideoPage {
        var page = YouTube.shorts(continuation).getOrThrow()
        // The first page can hold a single Short (the seed), which would leave the player empty
        // until the next page lands; like Android, read a second page straight away.
        var entries = page.entries
        if (continuation == null && entries.size < 5 && page.continuation != null) {
            val second = YouTube.shorts(page.continuation).getOrNull()
            if (second != null) {
                entries = entries + second.entries
                page = second
            }
        }
        val videos =
            entries.distinctBy { it.videoId }.map {
                SharedVideo(
                    id = it.videoId,
                    title = "",
                    channelName = "",
                    channelId = "",
                    // The sequence's own poster (and oar2.jpg) can be a gray or white frame; the plain
                    // thumbnail is always the video's own picture.
                    thumbnailUrl = "https://i.ytimg.com/vi/${it.videoId}/hqdefault.jpg",
                    durationSeconds = 0,
                    viewCount = 0,
                    uploadDate = "",
                    isShort = true,
                    isLive = false,
                )
            }
        return SharedVideoPage(videos, page.continuation)
    }

    /**
     * Everything about one Short that the feed leaves out: title, channel, counts, sound, linked
     * video, description and where its comments load from. Null when YouTube won't say.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortDetails(videoId: String): SharedShort? {
        val item = YouTube.reelItem(videoId).getOrNull() ?: return null
        val overlay = item.overlay ?: return null
        val video =
            SharedVideo(
                id = videoId,
                title = overlay.title.orEmpty(),
                channelName = overlay.channelName.orEmpty(),
                channelId = overlay.channelId.orEmpty(),
                thumbnailUrl = "https://i.ytimg.com/vi/$videoId/hqdefault.jpg",
                durationSeconds = 0,
                viewCount = item.description?.viewCount ?: 0,
                uploadDate = overlay.relativeTimestamp ?: item.description?.publishedDateText.orEmpty(),
                isShort = true,
                isLive = false,
                channelThumbnailUrl = overlay.channelAvatarUrl.orEmpty(),
            )
        val section = item.comments?.section
        return SharedShort(
            video = video,
            likeCount = overlay.likeCount ?: -1,
            commentCount = overlay.commentCount ?: -1,
            soundTitle = overlay.soundTitle.orEmpty(),
            linkedVideoId = overlay.companionVideoId.orEmpty(),
            linkedVideoTitle = overlay.companionVideoTitle.orEmpty(),
            description = item.description?.description?.text.orEmpty(),
            commentsToken = (section as? VideoCommentsSection.Open)?.token,
            commentsTurnedOff = section is VideoCommentsSection.TurnedOff,
        )
    }

    /** A page of a Short's comments, from [SharedShort.commentsToken] or a page's continuation. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortComments(token: String): SharedCommentPage {
        val page = YouTube.reelComments(token, ownVideoId = null).getOrThrow()
        return SharedCommentPage(
            page.comments.map(::sharedComment),
            page.continuation,
            page.totalText,
            page.sortOptions.map { SharedCommentSort(it.title, it.token) },
        )
    }

    /** Replies under a Short's comment, or their next page. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun shortCommentReplies(token: String): SharedCommentPage {
        val page = YouTube.reelCommentReplies(token, ownVideoId = null).getOrThrow()
        return SharedCommentPage(page.comments.map(::sharedComment), page.continuation, page.totalText)
    }

    /** A channel's community posts, or the next page when [continuation] is set. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun channelPosts(channelId: String, channelName: String, avatarUrl: String, continuation: String?): SharedPostPage {
        val page =
            if (continuation == null) {
                YouTube.communityPosts(channelId, channelName, avatarUrl).getOrThrow()
            } else {
                YouTube.communityPostsContinuation(continuation, channelName, avatarUrl).getOrThrow()
            }
        return SharedPostPage(page.posts.map(::sharedPost), page.continuation)
    }

    /** A community post's first page of comments, from [SharedPost.id] and [SharedPost.commentsParams]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun postComments(postId: String, params: String): SharedCommentPage {
        val page = YouTube.communityPostComments(postId, params.ifEmpty { null }).getOrThrow()
        return postCommentPage(page)
    }

    /**
     * Android's Oldest order: the comments from [newestToken] read to their end, or as far as
     * [OLDEST_PAGE_LIMIT] pages, then turned around with pinned ones left on top.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun postCommentsOldest(newestToken: String): SharedOldestComments {
        var comments = emptyList<Comment>()
        var continuation: String? = newestToken
        var pages = 0
        while (continuation != null && pages < OLDEST_PAGE_LIMIT) {
            val result = YouTube.communityPostCommentsContinuation(continuation)
            // A failure after the first page still shows what was read.
            val page = result.getOrNull() ?: if (pages == 0) result.getOrThrow() else break
            comments = (comments + page.comments).distinctBy { it.id }
            continuation = page.continuation
            pages++
        }
        val (pinned, rest) = comments.partition { it.isPinned }
        return SharedOldestComments((pinned + rest.asReversed()).map(::sharedComment), capped = continuation != null)
    }

    private fun postCommentPage(page: CommunityCommentsPage) =
        SharedCommentPage(
            page.comments.map(::sharedComment),
            page.continuation,
            null,
            page.sortOptions.map { SharedCommentSort(it.title, it.token) },
        )

    /** The next page of a post's comments, or the replies under one of them. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun postCommentsContinuation(token: String): SharedCommentPage {
        return postCommentPage(YouTube.communityPostCommentsContinuation(token).getOrThrow())
    }

    /** Replies under a comment, from [SharedComment.repliesToken], or their next page. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun commentReplies(token: String): SharedCommentPage {
        val page = YouTube.commentReplies(token, ownVideoId = null).getOrThrow()
        return SharedCommentPage(page.comments.map(::sharedComment), page.continuation, page.totalText)
    }

    /** A playlist's first page when [continuation] is null, otherwise the page it points to. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun playlist(playlistId: String, continuation: String?): SharedPlaylistPage {
        val page = YouTube.videoPlaylistPage(playlistId, continuation).getOrThrow()
        return SharedPlaylistPage(
            title = page.title,
            ownerName = page.ownerName,
            thumbnailUrl = page.thumbnailUrl,
            videoCount = page.videoCount ?: -1,
            videos = page.videos.map(::sharedVideo),
            continuation = page.continuation,
        )
    }

    /**
     * A channel tab's first page when [continuation] is null, otherwise the page it points to.
     * The first page also reads the landing page for the header, like Android's channel screen.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun channelTab(
        channelId: String,
        channelName: String,
        tab: SharedChannelTab,
        continuation: String?,
    ): SharedChannelPage {
        val owner = FeedItemOwner(id = channelId, name = channelName)
        if (continuation != null) {
            val content = YouTube.channelTabContinuation(continuation, owner, tab.kind).getOrThrow()
            return content.toSharedChannelPage(header = null)
        }
        val header = YouTube.channelLanding(channelId).getOrNull()?.header
        val content =
            YouTube
                .channelTab(channelId, tab.params, header?.let { FeedItemOwner(it.id, it.title, it.avatarUrl, it.handle) } ?: owner, tab.kind)
                .getOrThrow()
        return content.toSharedChannelPage(header)
    }
}

private fun ChannelTabContent.toSharedChannelPage(header: io.github.aedev.flow.innertube.pages.channel.ChannelHeader?): SharedChannelPage {
    val all = items + sections.flatMap { it.items }
    return SharedChannelPage(
        channelName = header?.title,
        avatarUrl = header?.avatarUrl?.takeIf { it.isNotBlank() },
        subscriberText = header?.subscriberCountText,
        videos = all.filterIsInstance<FeedItem.VideoItem>().map { sharedVideo(it.video) },
        shorts = all.filterIsInstance<FeedItem.ShortItem>().map { sharedVideo(it.video) },
        playlists =
            all.filterIsInstance<FeedItem.PlaylistItem>().map {
                SharedPlaylist(it.playlist.id, it.playlist.name, it.playlist.thumbnailUrl, it.playlist.videoCount)
            },
        continuation = continuation,
    )
}

/** The channel tabs the Mac app shows. */
enum class SharedChannelTab(internal val kind: ChannelTabKind, internal val params: String) {
    VIDEOS(ChannelTabKind.Videos, "EgZ2aWRlb3PyBgQKAjoA"),
    SHORTS(ChannelTabKind.Shorts, "EgZzaG9ydHPyBgUKA5oBAA=="),
    PLAYLISTS(ChannelTabKind.Playlists, "EglwbGF5bGlzdHPyBgoKCEIGCgIQaCIA"),
}

class SharedChannelPage(
    /** Only on a first page: the header comes from the channel's landing page. */
    val channelName: String?,
    val avatarUrl: String?,
    val subscriberText: String?,
    val videos: List<SharedVideo>,
    val shorts: List<SharedVideo>,
    val playlists: List<SharedPlaylist>,
    val continuation: String?,
)

class SharedPlaylist(val id: String, val title: String, val thumbnailUrl: String, val videoCount: Int)

class SharedCollaborator(val name: String, val channelId: String, val thumbnailUrl: String, val subscriberCountText: String)

class SharedWatchNext(
    val related: List<SharedVideo>,
    val relatedContinuation: String?,
    /** Null when the video has no comment section, or [commentsTurnedOff]. */
    val commentsToken: String?,
    val commentsTurnedOff: Boolean,
    /** The uploader's chapters, or YouTube's generated ones; empty when there are none. */
    val chapters: List<SharedChapter> = emptyList(),
    val likeCount: Long? = null,
    val subscriberText: String? = null,
    /** Where a stream's chat starts; only meaningful while it is live. */
    val liveChatToken: String? = null,
    /** Where a finished stream's chat replay starts, or null. */
    val chatReplayToken: String? = null,
    /** The "most replayed" curve, or null when the video has none. */
    val heatmap: SharedHeatmap? = null,
    /** The playlists, Mixes and Shorts shelves YouTube lists among the related videos. */
    val shelves: List<SharedRelatedShelf> = emptyList(),
    /** The "#tags" above the title, without the "#". */
    val hashtags: List<String> = emptyList(),
    /** The description's Music section. */
    val songs: List<SharedSong> = emptyList(),
    val songsTitle: String = "",
    /** The videos the description links on a line of their own. */
    val videoCards: List<SharedVideoCard> = emptyList(),
    /** "How this was made", empty when there's no disclosure. */
    val disclosureTitle: String = "",
    val disclosureText: String = "",
)

/** A song the video uses; [videoId] is empty when its card opens nothing Flow has. */
class SharedSong(
    val title: String,
    val artist: String,
    val album: String,
    val thumbnailUrl: String,
    val videoId: String,
)

class SharedVideoCard(
    val videoId: String,
    val startSeconds: Long,
    val title: String,
)

class SharedHeatPoint(val seconds: Double, val intensity: Double)

/** [peakStart] and [peakEnd] are both -1 when YouTube marks no stretch. */
class SharedHeatmap(
    val points: List<SharedHeatPoint>,
    val peakStart: Double,
    val peakEnd: Double,
    val peakLabel: String,
)

private fun sharedHeatmap(json: JsonElement): SharedHeatmap? {
    val heatmap = VideoHeatmapParser.parse(json) ?: return null
    // Android fills the longest labelled stretch harder than the rest.
    val peak = heatmap.highlights.maxByOrNull { it.endMs - it.startMs }
    return SharedHeatmap(
        points = heatmap.markers.map { SharedHeatPoint(it.startMs / 1000.0, it.intensity.toDouble()) },
        peakStart = peak?.let { it.startMs / 1000.0 } ?: -1.0,
        peakEnd = peak?.let { it.endMs / 1000.0 } ?: -1.0,
        peakLabel = peak?.label.orEmpty(),
    )
}

/** One Short in full. A count is -1 when YouTube doesn't give it; an empty string means there's none. */
class SharedShort(
    val video: SharedVideo,
    val likeCount: Long,
    val commentCount: Long,
    val soundTitle: String,
    val linkedVideoId: String,
    val linkedVideoTitle: String,
    val description: String,
    val commentsToken: String?,
    val commentsTurnedOff: Boolean,
)

class SharedChapter(val title: String, val startSeconds: Int, val thumbnailUrl: String?)

class SharedCommentPage(
    val comments: List<SharedComment>,
    val continuation: String?,
    val totalText: String?,
    /** The section's own sort menu (Top, then Newest), on its first page. */
    val sorts: List<SharedCommentSort> = emptyList(),
)

class SharedCommentSort(val title: String, val token: String)

/** A post's comments oldest first; [capped] when reading stopped before the oldest. */
class SharedOldestComments(val comments: List<SharedComment>, val capped: Boolean)

class SharedComment(
    val id: String,
    val author: String,
    val authorChannelId: String,
    val avatarUrl: String,
    val text: String,
    val publishedTime: String,
    val likeCountText: String,
    val replyCount: Int,
    val isPinned: Boolean,
    /** "Pinned by @name", or "" when YouTube didn't word it. */
    val pinnedByText: String = "",
    /** Loads this comment's replies through [FlowYouTube.commentReplies]; null when it has none. */
    val repliesToken: String? = null,
    /** The GIF or picture under the text; "" when there's none. */
    val imageUrl: String = "",
    val imageWidth: Int = 0,
    val imageHeight: Int = 0,
    /** Where Timed places the comment, in seconds; -1 when it points nowhere in the video. */
    val timedSeconds: Long = -1,
    /** Custom emoji that stand in for parts of [text]. */
    val emojis: List<SharedCommentEmoji> = emptyList(),
)

/** A custom emoji's picture, in place of [length] UTF-16 units of a comment's text from [start]. */
class SharedCommentEmoji(val start: Int, val length: Int, val url: String)

class SharedPlaylistPage(
    val title: String?,
    val ownerName: String?,
    val thumbnailUrl: String?,
    /** -1 when the header gives no count, or on a continuation. */
    val videoCount: Int,
    val videos: List<SharedVideo>,
    val continuation: String?,
)

class SharedVideoPage(
    val videos: List<SharedVideo>,
    val continuation: String?,
    val channels: List<SharedChannel> = emptyList(),
    val playlists: List<SharedPlaylist> = emptyList(),
    /** Search's filter menu (upload date, type, duration, sort), first page only. */
    val filterGroups: List<SharedFilterGroup> = emptyList(),
    /** A related lane's playlists and Shorts shelves, on its further pages. */
    val shelves: List<SharedRelatedShelf> = emptyList(),
)

class SharedPostPage(val posts: List<SharedPost>, val continuation: String?)

/**
 * A community post. [imageUrls] are its pictures as the feed crops them and [wholeImageUrls] the same
 * uncropped; [video] or [playlist] is what it shares, if anything.
 */
class SharedPost(
    val id: String,
    val authorName: String,
    val authorChannelId: String,
    val authorAvatarUrl: String,
    val text: String,
    val imageUrls: List<String>,
    val video: SharedVideo?,
    val wholeImageUrls: List<String>,
    val playlist: SharedPostPlaylist?,
    val pollChoices: List<SharedPollChoice>,
    val pollTotalText: String,
    val likeCountText: String,
    val commentCountText: String,
    val publishedTimeText: String,
    /** What [FlowYouTube.postComments] needs besides the id. */
    val commentsParams: String,
)

/** One choice of a post's poll. [voteRatio] is from 0 to 1, or -1 when YouTube didn't say. */
class SharedPollChoice(val text: String, val imageUrl: String, val votesText: String, val voteRatio: Double)

class SharedPostPlaylist(val id: String, val title: String, val thumbnailUrl: String, val videoCount: Int)

internal fun sharedPost(post: CommunityPost): SharedPost {
    val attachment = post.attachment
    return SharedPost(
        id = post.id,
        authorName = post.authorName,
        authorChannelId = post.authorChannelId.orEmpty(),
        authorAvatarUrl = post.authorAvatarUrl,
        text = post.text,
        imageUrls = (attachment as? PostAttachment.Images)?.urls.orEmpty(),
        video = (attachment as? PostAttachment.SharedVideo)?.video?.let(::sharedVideo),
        wholeImageUrls =
            (attachment as? PostAttachment.Images)?.urls.orEmpty()
                .map { ThumbnailUrlResolver.resolveCommunityPostImage(it, uncropped = true) },
        playlist =
            (attachment as? PostAttachment.SharedPlaylist)?.playlist?.let {
                SharedPostPlaylist(it.id, it.name, it.thumbnailUrl, it.videoCount)
            },
        pollChoices =
            (attachment as? PostAttachment.Poll)?.choices?.map {
                SharedPollChoice(
                    text = it.text,
                    imageUrl = it.imageUrl.orEmpty(),
                    votesText = it.voteCountText.orEmpty(),
                    voteRatio = it.voteRatio?.toDouble() ?: -1.0,
                )
            }.orEmpty(),
        pollTotalText = (attachment as? PostAttachment.Poll)?.totalVotesText.orEmpty(),
        likeCountText = post.likeCountText,
        commentCountText = post.commentCountText,
        publishedTimeText = post.publishedTimeText,
        commentsParams = post.commentEndpointParams.orEmpty(),
    )
}

class SharedFilterGroup(val title: String, val options: List<SharedFilterOption>)

/** [params] is the search token that applies this option on top of the current ones; empty clears it. */
class SharedFilterOption(val label: String, val selected: Boolean, val params: String)

/** A channel in search results; [subscriberCount] is 0 when YouTube doesn't say. */
class SharedChannel(val id: String, val name: String, val thumbnailUrl: String, val subscriberCount: Long)

/** The fields of Android's Video that the Mac app shows. */
class SharedVideo(
    val id: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val thumbnailUrl: String,
    val durationSeconds: Int,
    val viewCount: Long,
    val uploadDate: String,
    val isShort: Boolean,
    val isLive: Boolean,
    /** The channel's round picture, or "" when the list didn't include it. */
    val channelThumbnailUrl: String = "",
) {
    /** A premiere or scheduled stream that hasn't started. */
    var isUpcoming: Boolean = false
        internal set
}

internal fun sharedVideo(video: Video) = SharedVideo(
    id = video.id,
    title = video.title,
    channelName = video.channelName,
    channelId = video.channelId,
    thumbnailUrl = video.thumbnailUrl,
    durationSeconds = video.duration,
    viewCount = video.viewCount,
    uploadDate = video.uploadDate,
    isShort = video.isShort,
    isLive = video.isLive,
    channelThumbnailUrl = video.channelThumbnailUrl,
).apply { isUpcoming = video.isUpcoming }

internal fun sharedComment(comment: Comment) = SharedComment(
    id = comment.id,
    author = comment.author,
    authorChannelId = comment.authorChannelId,
    avatarUrl = comment.authorThumbnail,
    text = comment.text,
    publishedTime = comment.publishedTime,
    likeCountText = comment.likeCountText,
    replyCount = comment.replyCount,
    isPinned = comment.isPinned,
    pinnedByText = comment.pinnedByText.orEmpty(),
    repliesToken = comment.continuationToken,
    imageUrl = comment.image?.url.orEmpty(),
    imageWidth = comment.image?.width ?: 0,
    imageHeight = comment.image?.height ?: 0,
    timedSeconds = comment.timedSeconds() ?: -1,
    // A run of no length is a site's icon put in front of a link, not an emoji.
    emojis = comment.richText?.emojis.orEmpty()
        .filter { it.length > 0 }
        .map { SharedCommentEmoji(it.start, it.length, it.imageUrl) },
)

/** YouTube's own time for the comment, or else the first time its text points at. */
private fun Comment.timedSeconds(): Long? =
    timedAtMs?.let { it / 1_000 }
        ?: richText?.spans
            ?.filter { it.target is RichTextTarget.Timestamp }
            ?.minByOrNull { it.start }
            ?.let { (it.target as RichTextTarget.Timestamp).seconds }

/** A playlist card ([playlist] set) or a Shorts shelf, placed after [after] related videos. */
class SharedRelatedShelf(
    val after: Int,
    val playlist: SharedPlaylist?,
    /** A card's "Mix • Artist" line, or "". */
    val byline: String,
    val shortsTitle: String,
    val shorts: List<SharedVideo>,
)

private fun WatchRelatedResults.laneVideos(): List<Video> =
    entries.flatMap { entry -> (entry as? WatchRelatedEntry.Videos)?.videos?.mapNotNull(::relatedVideo).orEmpty() }

private fun WatchRelatedResults.shelves(videoId: String, offset: Int): List<SharedRelatedShelf> {
    var position = offset
    return entries.mapNotNull { entry ->
        when (entry) {
            is WatchRelatedEntry.Videos -> {
                position += entry.videos.mapNotNull(::relatedVideo).count { it.id != videoId }
                null
            }
            is WatchRelatedEntry.PlaylistCard -> SharedRelatedShelf(
                after = position,
                playlist = entry.playlist.let { SharedPlaylist(it.id, it.name, it.thumbnailUrl, it.videoCount) },
                byline = entry.labels.byline.orEmpty(),
                shortsTitle = "",
                shorts = emptyList(),
            )
            is WatchRelatedEntry.ShortsShelf -> SharedRelatedShelf(
                after = position,
                playlist = null,
                byline = "",
                shortsTitle = entry.title.orEmpty(),
                shorts = entry.shorts.filter { it.id != videoId }.map(::sharedVideo).withoutAiChannels(),
            )
        }
    }
}

private fun hashtags(json: JsonElement, videoId: String): List<String> =
    json.toWatchPageHeader(videoId).superTitle?.spans
        ?.mapNotNull { (it.target as? RichTextTarget.Hashtag)?.tag?.removePrefix("#") }
        .orEmpty()

/** Android drops AI-list channels from suggestions, as from its feeds. */
private fun List<SharedVideo>.withoutAiChannels() = filterNot { FlowAiList.blocks(it.channelId, it.channelName) }

/** The related lane's videos, Shorts shelves included, in YouTube's order. */
private fun WatchRelatedResults.videos(): List<Video> =
    entries.flatMap { entry ->
        when (entry) {
            is WatchRelatedEntry.Videos -> entry.videos.mapNotNull(::relatedVideo)
            is WatchRelatedEntry.ShortsShelf -> entry.shorts
            is WatchRelatedEntry.PlaylistCard -> emptyList()
        }
    }

/**
 * Android maps related videos in its repository layer (WatchMetadataVideoMapper), which
 * isn't shared yet; this is the same mapping, trimmed to what the Mac shows.
 */
private fun relatedVideo(cv: WatchMetadataResponse.CompactVideo): Video? {
    val id = cv.videoId ?: return null
    return Video(
        id = id,
        title = cv.title?.text().orEmpty(),
        channelName = cv.longBylineText?.text().orEmpty(),
        channelId = cv.channelId().orEmpty(),
        thumbnailUrl =
            cv.thumbnail?.bestUrl()?.let { ThumbnailUrlResolver.normalizeVideoThumbnail(id, it) }
                ?: ThumbnailUrlResolver.buildHighQualityYoutubeThumbnail(id),
        duration = if (cv.isLive) 0 else durationSeconds(cv.lengthText?.text()),
        viewCount = parseYouTubeViewCount(cv.viewCountText?.text()),
        uploadDate = cv.publishedTimeText?.text().orEmpty(),
        isLive = cv.isLive,
        isShort = cv.isShort,
    )
}

/** "1:02:03" or "4:05" as seconds; 0 when it isn't a duration. */
internal fun durationSeconds(text: String?): Int {
    val parts = text?.trim()?.split(':')?.map { it.toIntOrNull() ?: return 0 } ?: return 0
    if (parts.isEmpty() || parts.size > 3) return 0
    return parts.fold(0) { total, part -> total * 60 + part }
}

/**
 * Android's Timed order (CommentsPager.selectTimed): YouTube's own Timed list, complete at once,
 * or when it gives none, the timed comments among Newest and Top, read a page of each at a time.
 */
class SharedTimedComments(newestToken: String, topToken: String, private val reel: Boolean) {
    private var youTubeListToken: String? = newestToken
    private val cursors = mutableListOf<String?>(newestToken, topToken)
    private var found = emptyList<Comment>()

    /** Whether another [step] would read anything. */
    var hasMore = true
        private set

    /** Everything timed so far, latest first. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun step(): List<SharedComment> {
        // A Short's own tokens have no Timed list, so, like Android, read its pages instead.
        val listToken = youTubeListToken.takeUnless { reel }
        youTubeListToken = null
        val list = listToken?.let { YouTube.timedComments(it, null).getOrNull() }.orEmpty()
        if (list.isNotEmpty()) {
            found = list
            hasMore = false
        } else {
            for (index in cursors.indices) {
                val token = cursors[index] ?: continue
                val result =
                    if (reel) {
                        YouTube.reelComments(token, ownVideoId = null)
                    } else {
                        YouTube.comments(token, ownVideoId = null)
                    }
                // A failure with something already read still shows it, and can be tried again.
                val page = result.getOrNull() ?: if (found.isEmpty()) result.getOrThrow() else break
                found = found + page.comments
                cursors[index] = page.continuation.takeIf { page.comments.isNotEmpty() }
            }
            hasMore = cursors.any { it != null }
        }
        return found.distinctBy { it.id }
            .filter { it.timedSeconds() != null }
            .sortedWith(compareByDescending<Comment> { it.timedSeconds() }.thenByDescending { it.likeCount })
            .map(::sharedComment)
    }
}
