package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Comment
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.response.WatchMetadataResponse
import io.github.aedev.flow.innertube.pages.VideoCommentsSection
import io.github.aedev.flow.innertube.pages.WatchRelatedEntry
import io.github.aedev.flow.innertube.pages.WatchRelatedResults
import io.github.aedev.flow.innertube.pages.parseYouTubeViewCount
import io.github.aedev.flow.innertube.pages.relatedContinuationResults
import io.github.aedev.flow.innertube.pages.search.resultVideos
import io.github.aedev.flow.innertube.pages.watchRelatedResults
import io.github.aedev.flow.utils.ThumbnailUrlResolver
import kotlin.coroutines.cancellation.CancellationException

/**
 * What the Mac app calls. Swift sees each function as `async throws` and gets plain
 * value types back, so the Android models never leak into the SwiftUI code.
 */
object FlowYouTube {
    /** Videos for a search, or the next page of one when [continuation] is set. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun searchVideos(query: String, continuation: String?): SharedVideoPage {
        val page = YouTube.videoSearch(query, continuation = continuation).getOrThrow()
        return SharedVideoPage(page.resultVideos().map(::sharedVideo), page.continuation)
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
        return SharedWatchNext(
            related = related.videos().filter { it.id != videoId }.map(::sharedVideo),
            relatedContinuation = related.continuation,
            commentsToken = (section as? VideoCommentsSection.Open)?.token,
            commentsTurnedOff = section is VideoCommentsSection.TurnedOff,
        )
    }

    /** More of the related lane, from [SharedWatchNext.relatedContinuation]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun moreRelated(continuation: String): SharedVideoPage {
        val related = YouTube.relatedContinuationJson(continuation).getOrThrow().relatedContinuationResults(YouTube.locale.hl)
        return SharedVideoPage(related.videos().map(::sharedVideo), related.continuation)
    }

    /** A page of comments, from a watch page's comments token or a page's continuation. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun comments(token: String): SharedCommentPage {
        val page = YouTube.comments(token, ownVideoId = null).getOrThrow()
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
}

class SharedWatchNext(
    val related: List<SharedVideo>,
    val relatedContinuation: String?,
    /** Null when the video has no comment section, or [commentsTurnedOff]. */
    val commentsToken: String?,
    val commentsTurnedOff: Boolean,
)

class SharedCommentPage(val comments: List<SharedComment>, val continuation: String?, val totalText: String?)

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
)

class SharedPlaylistPage(
    val title: String?,
    val ownerName: String?,
    val thumbnailUrl: String?,
    /** -1 when the header gives no count, or on a continuation. */
    val videoCount: Int,
    val videos: List<SharedVideo>,
    val continuation: String?,
)

class SharedVideoPage(val videos: List<SharedVideo>, val continuation: String?)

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
)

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
)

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
)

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
