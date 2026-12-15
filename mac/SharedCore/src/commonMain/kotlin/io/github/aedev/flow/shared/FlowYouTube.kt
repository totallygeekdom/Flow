package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.pages.search.resultVideos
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
}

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
