package io.github.aedev.flow.shared

import io.github.aedev.flow.ui.components.shared.card.VideoCardPreferences
import io.github.aedev.flow.ui.components.shared.card.deArrowThumbnailMode
import io.github.aedev.flow.data.model.DeArrowContent
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.repository.DeArrowBrandingPolicy
import io.github.aedev.flow.data.repository.DeArrowRepository
import io.github.aedev.flow.ui.components.DeArrowLookup
import io.github.aedev.flow.ui.components.shared.card.CardThumbnailPolicy
import io.ktor.client.HttpClient
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlin.time.TimeSource

/** What a video card shows under DeArrow. */
class SharedDeArrowCard(
    /** DeArrow's title, or null to keep the video's own. */
    val title: String?,
    /** The picture to load; null holds the empty box until DeArrow answers ("thumbnails only"). */
    val imageUrl: String?,
    /** What to load when [imageUrl] can't be: DeArrow answers 204 for a frame it hasn't drawn yet. */
    val fallbackUrl: String?,
    /** [imageUrl] is DeArrow's frame, which earns the badge once it shows. */
    val isDeArrowImage: Boolean,
    /** No answer yet, or an old one: call [FlowDeArrow.fetch]. */
    val needsFetch: Boolean,
)

/**
 * Android's DeArrow for the Mac app: the repository asks and caches, the branding and card
 * thumbnail policies decide. The Mac keeps the four switches and only calls this when DeArrow is on.
 */
object FlowDeArrow {
    private val started = TimeSource.Monotonic.markNow()
    private val repository by lazy {
        DeArrowRepository(HttpClient(platformHttpEngine()), Dispatchers.IO) { started.elapsedNow().inWholeMilliseconds }
    }

    /** What to show now, from what has already been answered. */
    fun card(
        videoId: String,
        thumbnailUrl: String,
        durationSeconds: Int,
        isShort: Boolean,
        isLive: Boolean,
        isUpcoming: Boolean,
        randomFrame: Boolean,
        thumbnailsOnly: Boolean,
    ): SharedDeArrowCard {
        val video = video(videoId, thumbnailUrl, durationSeconds, isShort, isLive, isUpcoming)
        val answered = repository.isCached(videoId)
        return show(video, repository.cached(videoId), answered, randomFrame, thumbnailsOnly, !answered || repository.isStale(videoId))
    }

    /** [card] once DeArrow has answered, or failed to. */
    suspend fun fetch(
        videoId: String,
        thumbnailUrl: String,
        durationSeconds: Int,
        isShort: Boolean,
        isLive: Boolean,
        isUpcoming: Boolean,
        randomFrame: Boolean,
        thumbnailsOnly: Boolean,
    ): SharedDeArrowCard {
        val video = video(videoId, thumbnailUrl, durationSeconds, isShort, isLive, isUpcoming)
        return show(video, repository.branding(videoId), true, randomFrame, thumbnailsOnly, false)
    }

    /** Only the title, for the video page and Shorts cards. */
    suspend fun title(videoId: String): String? =
        repository.branding(videoId)?.let {
            DeArrowBrandingPolicy.resolve(it, videoId, 0, useRandomFrame = false, isLiveOrUpcoming = false)?.title
        }

    internal fun show(
        video: Video,
        content: DeArrowContent?,
        answered: Boolean,
        randomFrame: Boolean,
        thumbnailsOnly: Boolean,
        needsFetch: Boolean,
    ): SharedDeArrowCard {
        // As on Android, "thumbnails only" always wants a random frame.
        val result = content?.let {
            DeArrowBrandingPolicy.resolve(
                content = it,
                videoId = video.id,
                fallbackDurationSeconds = video.duration,
                useRandomFrame = randomFrame || thumbnailsOnly,
                isLiveOrUpcoming = video.isLive || video.isUpcoming,
            )
        }
        val thumbnail = CardThumbnailPolicy.resolve(video, DeArrowLookup(result, answered),
            VideoCardPreferences(deArrowEnabled = true, deArrowThumbnailsOnly = thumbnailsOnly).deArrowThumbnailMode)
        val own = video.thumbnailUrl.ifEmpty { null }
        val frame = "https://i.ytimg.com/vi/${video.id}/hq2.jpg"
        val replaced = result?.thumbnailUrl != null
        // A stored DeArrow frame goes first; otherwise YouTube's frame takes the uploader's place.
        val image = when {
            thumbnail.url == null -> null
            replaced -> result?.thumbnailUrl
            thumbnail.youTubeFrames && !video.isShort -> frame
            else -> own
        }
        val fallback = if (thumbnail.youTubeFrames) frame else own
        return SharedDeArrowCard(result?.title, image, fallback, replaced, needsFetch)
    }

    private fun video(
        videoId: String,
        thumbnailUrl: String,
        durationSeconds: Int,
        isShort: Boolean,
        isLive: Boolean,
        isUpcoming: Boolean,
    ) = Video(
        id = videoId,
        title = "",
        channelName = "",
        channelId = "",
        thumbnailUrl = thumbnailUrl,
        duration = durationSeconds,
        viewCount = 0,
        uploadDate = "",
        isShort = isShort,
        isLive = isLive,
        isUpcoming = isUpcoming,
    )
}
