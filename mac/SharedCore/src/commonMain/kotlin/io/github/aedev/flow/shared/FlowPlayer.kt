package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.YouTubeClient
import io.github.aedev.flow.innertube.models.YouTubeLocale
import io.github.aedev.flow.innertube.models.response.PlayerResponse
import kotlin.coroutines.cancellation.CancellationException

/**
 * The player request, made with Android's InnerTube client: a video's details, streams and caption
 * list. Android asks VISIONOS first (see InnerTubeVideoStreamExtractor); its fallbacks for refused
 * videos are not here yet.
 */
object FlowPlayer {
    private val client = YouTubeClient.VISIONOS

    /** Stream URLs have to be fetched with the user agent of the client that was given them. */
    val streamUserAgent: String get() = client.userAgent

    @Throws(Throwable::class, CancellationException::class)
    suspend fun player(videoId: String): SharedPlayer {
        if (YouTube.visitorData.isNullOrBlank()) mintVisitor()
        var response = request(videoId)
        // "Sign in to confirm you're not a bot": the visitor id was refused. A fresh one is accepted.
        if (response.playabilityStatus.status == "LOGIN_REQUIRED") {
            resetVisitor()
            mintVisitor()
            response = request(videoId)
        }
        return sharedPlayer(response)
    }

    /** Forgets the anonymous visitor id, for when YouTube starts refusing the URLs it handed out. */
    fun resetVisitor() {
        YouTube.visitorData = null
    }

    private suspend fun mintVisitor() {
        YouTube.visitorData().getOrNull()?.takeIf { it.isNotBlank() }?.let { YouTube.visitorData = it }
    }

    private suspend fun request(videoId: String): PlayerResponse =
        YouTube
            .player(
                videoId,
                client = client,
                localeOverride = YouTubeLocale.EXTRACTION,
                apiUrl = YouTubeClient.API_URL_YOUTUBE,
            ).getOrThrow()
}

internal fun sharedPlayer(response: PlayerResponse): SharedPlayer {
    val status = response.playabilityStatus
    val details = response.videoDetails
    val streaming = response.streamingData
    val captions = response.captions?.playerCaptionsTracklistRenderer
    val adaptive = streaming?.adaptiveFormats.orEmpty()
    // YouTube ships a loudness-flattened (DRC) copy of some audio tracks; take the untouched one.
    val untouched = adaptive.filter { it.isAudio && !it.isDynamicRangeCompressed }.map { it.itag to it.audioTrack?.id }.toSet()
    return SharedPlayer(
        refusal =
            if (status.status == "OK") {
                null
            } else {
                status.reason ?: status.messages?.firstOrNull() ?: "This video can't be played (${status.status})."
            },
        videoId = details?.videoId.orEmpty(),
        title = details?.title.orEmpty(),
        channelName = details?.author.orEmpty(),
        channelId = details?.channelId.orEmpty(),
        lengthSeconds = details?.lengthSeconds?.toLongOrNull() ?: 0,
        viewCount = details?.viewCount?.toLongOrNull() ?: -1,
        thumbnailUrl = details?.thumbnail?.thumbnails?.maxByOrNull { it.width ?: 0 }?.url,
        description = details?.shortDescription.orEmpty(),
        isLive = details?.isLive == true,
        hlsManifestUrl = streaming?.hlsManifestUrl,
        muxedFormats = streaming?.formats.orEmpty().mapNotNull(::sharedStream),
        adaptiveFormats =
            adaptive
                .filterNot { it.isDynamicRangeCompressed && (it.itag to it.audioTrack?.id) in untouched }
                .mapNotNull(::sharedStream),
        captionTracks =
            captions?.captionTracks.orEmpty().mapNotNull { track ->
                val code = track.languageCode ?: return@mapNotNull null
                val url = track.baseUrl ?: return@mapNotNull null
                SharedCaptionTrack(code, track.name?.text ?: code, url, track.kind == "asr", track.isTranslatable == true)
            },
        captionTranslationLanguages = captions?.translationLanguages.orEmpty().mapNotNull { it.languageCode },
        storyboardSpec = response.storyboards?.playerStoryboardSpecRenderer?.spec,
    )
}

// A format without a plain url needs signature decoding, which VISIONOS answers never do.
private fun sharedStream(format: PlayerResponse.StreamingData.Format): SharedStream? {
    val url = format.url ?: return null
    return SharedStream(
        itag = format.itag,
        url = url,
        mimeType = format.mimeType,
        bitrate = format.bitrate,
        width = format.width ?: 0,
        height = format.height ?: 0,
        qualityLabel = format.qualityLabel,
        isDefaultAudioTrack = format.audioTrack?.audioIsDefault ?: true,
        fps = format.fps ?: 0,
    )
}

/** [refusal] is YouTube's reason when it won't play the video; the rest is then mostly empty. */
class SharedPlayer(
    val refusal: String?,
    val videoId: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val lengthSeconds: Long,
    /** -1 when YouTube didn't say. */
    val viewCount: Long,
    val thumbnailUrl: String?,
    val description: String,
    val isLive: Boolean,
    val hlsManifestUrl: String?,
    val muxedFormats: List<SharedStream>,
    val adaptiveFormats: List<SharedStream>,
    val captionTracks: List<SharedCaptionTrack>,
    val captionTranslationLanguages: List<String>,
    val storyboardSpec: String? = null,
)

/** [width] and [height] are 0 for audio. */
class SharedStream(
    val itag: Int,
    val url: String,
    val mimeType: String,
    val bitrate: Int,
    val width: Int,
    val height: Int,
    val qualityLabel: String?,
    val isDefaultAudioTrack: Boolean,
    /** 0 for audio, or when YouTube didn't say. */
    val fps: Int = 0,
)

class SharedCaptionTrack(
    val languageCode: String,
    val name: String,
    val baseUrl: String,
    val isAutomatic: Boolean,
    val isTranslatable: Boolean,
)
