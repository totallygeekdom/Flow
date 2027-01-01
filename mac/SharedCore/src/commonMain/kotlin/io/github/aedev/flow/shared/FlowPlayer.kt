package io.github.aedev.flow.shared

import io.github.aedev.flow.player.stream.instance.YouTubeFailure
import io.github.aedev.flow.player.stream.StreamSizeEstimator
import kotlin.math.abs
import io.github.aedev.flow.player.audio.LoudnessGain
import io.github.aedev.flow.player.stream.selectAudioVariants
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.YouTubeClient
import io.github.aedev.flow.innertube.models.YouTubeLocale
import io.github.aedev.flow.innertube.models.response.PlayerResponse
import io.github.aedev.flow.player.error.StreamDenialClassifier
import io.github.aedev.flow.player.error.StreamDenialKind
import io.github.aedev.flow.player.stream.LiveDetectionRules
import io.github.aedev.flow.player.stream.PlayabilityVerdict
import io.github.aedev.flow.shared.compat.ConcurrentHashMap
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Clock
import kotlin.time.Duration.Companion.minutes
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * The player request, made with Android's InnerTube client: a video's details, streams and caption
 * list. When YouTube refuses, the other clients are asked in Android's order
 * (InnerTubeVideoStreamExtractor.walkLadder). Android's web client with SABR and its TV_TIZEN client
 * are not here: they need a streaming format AVPlayer can't read, or decoded links.
 */
object FlowPlayer {
    private const val PER_CLIENT_TIMEOUT_MS = 6000L

    private val gates = ClientGates()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun player(videoId: String): SharedPlayer {
        val instance = FlowInstance.current() ?: return youTubePlayer(videoId)
        var answered: SharedPlayer? = null
        val playing =
            FlowInstance.fallback.resolve(
                videoId = videoId,
                instance = instance,
                hedged = true,
                failure = { failureOf(answered) },
                askInstance = { FlowInstance.streams(it, videoId) },
                askYouTube = { youTubePlayer(videoId).also { answered = it }.takeIf { it.refusal == null } },
            )
        // Neither played it: YouTube's own words are the ones worth showing.
        return playing ?: answered ?: youTubePlayer(videoId)
    }

    /** What YouTube's answer says about asking the user's server instead. */
    private fun failureOf(answer: SharedPlayer?): YouTubeFailure {
        val refusal = answer?.refusal ?: return YouTubeFailure.NETWORK
        val paid = Regex("""members-only|join this (youtube )?channel|channel's members|requires payment""", RegexOption.IGNORE_CASE)
        return when {
            paid.containsMatchIn(refusal) -> YouTubeFailure.FINAL
            PlayabilityVerdict.isBotWall(refusal) -> YouTubeFailure.NETWORK
            else -> YouTubeFailure.VIDEO
        }
    }

    private suspend fun youTubePlayer(videoId: String): SharedPlayer {
        if (YouTube.visitorData.isNullOrBlank()) mintVisitor()
        var outcome = walk(videoId)
        var freshVisitorWalled = false
        // A bot wall refuses the visitor, not the video, so ask once more as someone new.
        if (outcome.player == null && PlayabilityVerdict.wallExplains(outcome.reasons)) {
            resetVisitor()
            mintVisitor()
            outcome = walk(videoId)
            freshVisitorWalled = PlayabilityVerdict.wallExplains(outcome.reasons)
        }
        outcome.player?.let { it.passedOver = outcome.reasons.joinToString("; ") }
        outcome.refusal?.let { it.error = playerError(outcome.reasons, freshVisitorWalled, it.refusal.orEmpty()) }
        return outcome.player ?: outcome.refusal ?: throw (outcome.error ?: IllegalStateException("YouTube didn't answer."))
    }

    /**
     * YouTube refused to serve [streamUrl] during playback. The client that handed it out is left out
     * for half an hour, as Android does, so the next [player] call asks a different one.
     */
    fun reportRefused(streamUrl: String, videoId: String) {
        val instance = FlowInstance.current()
        if (instance != null) {
            FlowInstance.fallback.onStreamsRefused(videoId)
            // The server's streams say nothing about a YouTube client.
            if (streamUrl.startsWith(instance.url)) return
        }
        if (!gates.reportDenied(streamUrl)) return
        // These two are walled per visitor, so their next try needs a new one.
        if (StreamDenialClassifier.clientOf(streamUrl) in VISITOR_WALLED) resetVisitor()
    }

    /** Forgets the anonymous visitor id, for when YouTube starts refusing the URLs it handed out. */
    fun resetVisitor() {
        YouTube.visitorData = null
    }

    /** Android's "Reset YouTube session": a new visitor, and no client held back. */
    fun resetSession() {
        resetVisitor()
        gates.clear()
    }

    /**
     * Android's ClientLadder.preferredStep for the clients that hand out links AVPlayer can read.
     * Web, mobile web and TV need SABR or decoded links, so they aren't offered on the Mac.
     */
    private fun preferredClients(): List<YouTubeClient> =
        when (KeyValueStore.string("stream_client")) {
            "visionos_experimental" -> listOf(YouTubeClient.VISIONOS_1_06)
            "tv_simply" -> listOf(YouTubeClient.TVHTML5_SIMPLY)
            "android_vr" -> ANDROID_VR
            else -> emptyList()
        }

    private suspend fun mintVisitor() {
        YouTube.visitorData().getOrNull()?.takeIf { it.isNotBlank() }?.let { YouTube.visitorData = it }
    }

    private suspend fun walk(videoId: String): LadderOutcome =
        walkLadder(gates, preferredClients()) { client ->
            withTimeoutOrNull(PER_CLIENT_TIMEOUT_MS) {
                YouTube.player(
                    videoId,
                    client = client,
                    localeOverride = YouTubeLocale.EXTRACTION,
                    apiUrl = YouTubeClient.API_URL_YOUTUBE,
                )
            }?.getOrThrow()
        }
}

private val VISITOR_WALLED = setOf("VISIONOS", "ANDROID_VR")

/** Which clients playback was recently refused for. Android's ClientGateRegistry, without its web tokens. */
internal class ClientGates(private val time: TimeSource = TimeSource.Monotonic) {
    private val until = ConcurrentHashMap<String, TimeMark>()

    fun clear() = until.clear()

    /** True when the refusal counts against the client: an expired link doesn't. */
    fun reportDenied(url: String): Boolean {
        val client = StreamDenialClassifier.clientOf(url) ?: return false
        val kind = StreamDenialClassifier.classify(url, nowSeconds = nowSeconds())
        if (kind == StreamDenialKind.URL_EXPIRED) return false
        until[client] = time.markNow() + 30.minutes
        return true
    }

    fun isGated(client: YouTubeClient): Boolean = until[client.clientName.uppercase()]?.hasNotPassedNow() == true

    private fun nowSeconds(): Long = Clock.System.now().epochSeconds
}

private val FAST_CLIENTS = listOf(YouTubeClient.VISIONOS)

// The same lists as Android's ClientLadder and InnerTubeVideoStreamExtractor.
private val ANDROID_VR =
    listOf(
        YouTubeClient.ANDROID_VR_1_65_10,
        YouTubeClient.ANDROID_VR_1_61_48,
        YouTubeClient.ANDROID_VR_NO_AUTH,
        YouTubeClient.ANDROID_VR_1_43_32,
    )
// Android goes on to its SABR and TV paths, which aren't here. These two still answer for some
// videos YouTube walls off from every client above.
private val LAST_RESORT = listOf(YouTubeClient.MOBILE, YouTubeClient.VISIONOS_1_06, YouTubeClient.IPADOS)
private val LIVE_CLIENTS = listOf(YouTubeClient.VISIONOS, YouTubeClient.ANDROID_VR_1_65_10)

internal class LadderOutcome(
    val player: SharedPlayer?,
    val reasons: List<String>,
    val error: Throwable?,
    /** YouTube's refusal, when every client gave one. */
    val refusal: SharedPlayer? = null,
)

/** Asks each client in turn until one gives streams AVPlayer can play. [request] is null on a timeout. */
internal suspend fun walkLadder(
    gates: ClientGates,
    preferred: List<YouTubeClient> = emptyList(),
    request: suspend (YouTubeClient) -> PlayerResponse?,
): LadderOutcome {
    val reasons = mutableListOf<String>()
    var error: Throwable? = null
    var refused: SharedPlayer? = null
    // Plays, but only as one low-quality file: kept in case nothing better answers.
    var lowQuality: SharedPlayer? = null
    var live = false

    suspend fun ask(
        clients: List<YouTubeClient>,
        retryTimeout: Boolean = false,
    ): SharedPlayer? {
        for (client in clients) {
            val response =
                try {
                    request(client) ?: if (retryTimeout) request(client) else null
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = e
                    reasons += "${client.clientName}: exception=${e.message}"
                    continue
                }
            if (response == null) {
                reasons += "${client.clientName}: timeout or null response"
                continue
            }
            val status = response.playabilityStatus
            if (status.status != "OK") {
                reasons += "${client.clientName}: ${PlayabilityVerdict.refusal(status, response.videoDetails != null)}"
                // The first client's answer is the one worth showing if they all refuse.
                if (refused == null) refused = sharedPlayer(response, client)
                continue
            }
            val player = sharedPlayer(response, client)
            val isLive =
                LiveDetectionRules.isLiveNow(
                    isLive = response.videoDetails?.isLive,
                    isPostLiveDvr = response.videoDetails?.isPostLiveDvr,
                    hasLiveStreamability = status.liveStreamability != null,
                    hasHlsManifest = !player.hlsManifestUrl.isNullOrBlank(),
                    hasAdaptiveFormats = player.adaptiveFormats.isNotEmpty(),
                )
            if (isLive) {
                if (!player.hlsManifestUrl.isNullOrBlank()) return player
                if (response.videoDetails?.isLive == true) {
                    live = true
                    reasons += "${client.clientName}: live but no hls manifest"
                    continue
                }
            }
            val playsSeparately =
                player.adaptiveFormats.any { it.mimeType.startsWith("video/mp4") && "avc1" in it.mimeType } &&
                    player.adaptiveFormats.any { it.mimeType.startsWith("audio/mp4") }
            if (playsSeparately) return player
            if (player.muxedFormats.isNotEmpty() && lowQuality == null) lowQuality = player
            reasons += "${client.clientName}: no streams AVPlayer can play"
        }
        return null
    }

    fun outcome(player: SharedPlayer?) = LadderOutcome(player, reasons, error)

    // The Stream client setting is asked first; a failure falls through to the usual order.
    ask(preferred.filterNot(gates::isGated), retryTimeout = true)?.let { return outcome(it) }
    ask(FAST_CLIENTS.filterNot(gates::isGated), retryTimeout = true)?.let { return outcome(it) }
    if (live) ask(LIVE_CLIENTS)?.let { return outcome(it) }
    ask(ANDROID_VR.filterNot { gates.isGated(it) || it in preferred })?.let { return outcome(it) }
    ask(LAST_RESORT.filterNot { gates.isGated(it) || it in preferred })?.let { return outcome(it) }
    // A client that plays for a minute beats one that plays nothing.
    ask((FAST_CLIENTS + ANDROID_VR + LAST_RESORT).filter(gates::isGated))?.let { return outcome(it) }
    // A wall is no answer about the video: leave it to the caller to retry before reporting it.
    return LadderOutcome(lowQuality, reasons, error, refused)
}

internal fun sharedPlayer(
    response: PlayerResponse,
    client: YouTubeClient = YouTubeClient.VISIONOS,
): SharedPlayer {
    val status = response.playabilityStatus
    val details = response.videoDetails
    val streaming = response.streamingData
    val captions = response.captions?.playerCaptionsTracklistRenderer
    val adaptive = streaming?.adaptiveFormats.orEmpty()
    // Audio comes in several copies: Android's usual pick, plus the DRC one "Stable volume" asks for.
    val usual = adaptive.selectAudioVariants()
    val stable = adaptive.selectAudioVariants(stable = true).filter { it.isAudio && it.isDynamicRangeCompressed && it !in usual }
    val audioConfig = response.playerConfig?.audioConfig
    fun gain(format: PlayerResponse.StreamingData.Format) =
        LoudnessGain.gainDb(audioConfig, format.loudnessDb, format.trackAbsoluteLoudnessLkfs)?.toDouble() ?: 0.0
    return SharedPlayer(
        userAgent = client.userAgent,
        downloads = SharedDownloadOptions(adaptive),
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
        muxedFormats = streaming?.formats.orEmpty().mapNotNull { sharedStream(it, 0.0) },
        adaptiveFormats =
            (usual + stable).mapNotNull { format -> sharedStream(format, gain(format)) },
        loudnessGainDb = LoudnessGain.gainDb(audioConfig, null)?.toDouble() ?: 0.0,
        storyboardSpec = response.storyboards?.playerStoryboardSpecRenderer?.spec,
    ).apply {
        captionRenderer = captions
        dataUse = dataUseOf(adaptive, (details?.lengthSeconds?.toLongOrNull() ?: 0) * 1000)
        // Casting needs every copy of the sound: the usual pick is often Opus, which TVs can't play.
        allAudio = adaptive.filter { it.isAudio }.mapNotNull { sharedStream(it, gain(it)) }
    }
}

/** Android's "Data use by quality" (Details): the sound counted is the one "Video audio quality" would play. */
private fun dataUseOf(formats: List<PlayerResponse.StreamingData.Format>, durationMs: Long): List<SharedDataUse> {
    val quality = KeyValueStore.string("videoAudioQuality")
    val counted =
        if (quality != "Low" && quality != "Medium") {
            formats
        } else {
            val kept =
                formats.filter { it.isAudio }.groupBy { it.audioTrack?.id }.values.mapNotNull { track ->
                    if (quality == "Low") {
                        track.minByOrNull { it.averageBitrate ?: it.bitrate }
                    } else {
                        track.minByOrNull { abs((it.averageBitrate ?: it.bitrate) - 70_000) }
                    }
                }
            formats.filter { !it.isAudio || it in kept }
        }
    return StreamSizeEstimator.bytesByHeight(counted, null, durationMs).map { SharedDataUse(it.first, it.second) }
}

/** What playing the whole video takes at [height]. */
class SharedDataUse(val height: Int, val bytes: Long)

// A format without a plain url needs signature decoding, which VISIONOS answers never do.
private fun sharedStream(format: PlayerResponse.StreamingData.Format, gainDb: Double): SharedStream? {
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
        audioTrackId = format.audioTrack?.id.orEmpty(),
        audioTrackName = format.audioTrack?.displayName.orEmpty(),
        isStableVolume = format.isDynamicRangeCompressed,
        loudnessGainDb = gainDb,
        sampleRate = format.audioSampleRate ?: 0,
        contentLength = format.contentLength ?: 0,
        initStart = format.initRange?.start?.toLongOrNull() ?: -1,
        initEnd = format.initRange?.end?.toLongOrNull() ?: -1,
        indexStart = format.indexRange?.start?.toLongOrNull() ?: -1,
        indexEnd = format.indexRange?.end?.toLongOrNull() ?: -1,
    )
}

/** [refusal] is YouTube's reason when it won't play the video; the rest is then mostly empty. */
class SharedPlayer(
    /** Stream URLs have to be fetched with the user agent of the client that was given them. */
    val userAgent: String,
    /** What the download sheet offers. */
    val downloads: SharedDownloadOptions = SharedDownloadOptions(emptyList()),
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
    val storyboardSpec: String? = null,
    /** The video's own loudness gain, for streams that carry their sound inside (HLS). */
    val loudnessGainDb: Double = 0.0,
) {
    internal var captionRenderer: PlayerResponse.Captions.PlayerCaptionsTracklistRenderer? = null

    internal var allAudio: List<SharedStream> = emptyList()

    var dataUse: List<SharedDataUse> = emptyList()
        internal set

    /** Which clients were asked before the one that answered, and why each wouldn't do; for the log. */
    var passedOver: String = ""
        internal set

    /** Set alongside [refusal] by [FlowPlayer.player]. */
    var error: SharedPlayerError? = null
        internal set
}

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
    /** Set on dubbed videos, which carry one audio stream per language. */
    val audioTrackId: String = "",
    val audioTrackName: String = "",
    /** The range-compressed ("Stable volume") copy of an audio track. */
    val isStableVolume: Boolean = false,
    /** How far YouTube's loudness data says to turn this audio down, in dB; 0 when it says nothing. */
    val loudnessGainDb: Double = 0.0,
    /** 0 when YouTube didn't say. */
    val sampleRate: Int = 0,
    val contentLength: Long = 0,
    /** Byte ranges of the file's init segment and segment index, -1 when YouTube didn't say. */
    val initStart: Long = -1,
    val initEnd: Long = -1,
    val indexStart: Long = -1,
    val indexEnd: Long = -1,
)
