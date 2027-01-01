package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.VideoInstance
import io.github.aedev.flow.data.local.VideoInstanceKind
import io.github.aedev.flow.data.local.VideoInstanceUse
import io.github.aedev.flow.innertube.models.YouTubeClient
import io.github.aedev.flow.player.stream.instance.InstanceBase
import io.github.aedev.flow.player.stream.instance.InstanceFallback
import io.github.aedev.flow.player.stream.instance.InvidiousVideo
import io.github.aedev.flow.player.stream.instance.PipedVideo
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsText
import io.ktor.http.isSuccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlin.time.Clock
import kotlin.time.TimeSource

/** What trying a video through a server found. Each has Android's wording in the settings sheet. */
enum class SharedInstanceProblem { WORKS, UNREACHABLE, NOT_AN_INSTANCE, REFUSED, NO_STREAMS, NOT_RELAYING }

private sealed interface InstanceAnswer {
    class Streams(val player: SharedPlayer, val relayProbe: String?, val liveOnly: Boolean) : InstanceAnswer
    data object NoStreams : InstanceAnswer
    data object Refused : InstanceAnswer
    data object NotAnInstance : InstanceAnswer
    data object Unreachable : InstanceAnswer
}

/**
 * The user's own Invidious or Piped server (#2739): Android's InstanceApi and InstanceStreams, asking
 * with ktor. The answers are read and the turn with YouTube decided by Android's own code.
 */
object FlowInstance {
    private const val TIMEOUT_MS = 12_000L
    private const val MAX_RESPONSE_CHARS = 8 * 1024 * 1024
    private const val CHECK_VIDEO_ID = "jNQXAC9IVRw"

    private val started = TimeSource.Monotonic.markNow()
    internal val fallback = InstanceFallback<SharedPlayer>(clockMs = { started.elapsedNow().inWholeMilliseconds })
    private val client by lazy { HttpClient(platformHttpEngine()) }
    private var used: VideoInstance? = null

    private val json =
        Json {
            ignoreUnknownKeys = true
            isLenient = true
            coerceInputValues = true
            explicitNulls = false
        }

    /** The address [text] stands for, or null when it isn't one. */
    fun normalizeUrl(text: String): String? = VideoInstance.normalizeUrl(text)

    /** The server set in Settings; a change forgets what was learned about the last one. */
    internal fun current(): VideoInstance? {
        val instance =
            KeyValueStore.string("video_instance_url")?.let(VideoInstance::normalizeUrl)?.let { url ->
                VideoInstance(
                    url,
                    VideoInstanceKind.fromKey(KeyValueStore.string("video_instance_kind")),
                    VideoInstanceUse.fromKey(KeyValueStore.string("video_instance_use")),
                )
            }
        if (instance != used) {
            used = instance
            fallback.reset()
        }
        return instance
    }

    internal suspend fun streams(instance: VideoInstance, videoId: String): SharedPlayer? =
        (ask(instance, videoId) as? InstanceAnswer.Streams)?.player

    /** Plays a known video through the server, as Android does before saving it. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun check(url: String, kind: String): SharedInstanceProblem {
        val address = VideoInstance.normalizeUrl(url) ?: return SharedInstanceProblem.UNREACHABLE
        return when (val answer = ask(VideoInstance(address, VideoInstanceKind.fromKey(kind)), CHECK_VIDEO_ID)) {
            is InstanceAnswer.Streams ->
                if (relays(answer)) SharedInstanceProblem.WORKS else SharedInstanceProblem.NOT_RELAYING
            InstanceAnswer.Refused -> SharedInstanceProblem.REFUSED
            InstanceAnswer.NoStreams -> SharedInstanceProblem.NO_STREAMS
            InstanceAnswer.NotAnInstance -> SharedInstanceProblem.NOT_AN_INSTANCE
            InstanceAnswer.Unreachable -> SharedInstanceProblem.UNREACHABLE
        }
    }

    private suspend fun ask(instance: VideoInstance, videoId: String): InstanceAnswer {
        val url =
            when (instance.kind) {
                VideoInstanceKind.INVIDIOUS -> "${instance.url}/api/v1/videos/$videoId?local=true"
                VideoInstanceKind.PIPED -> "${instance.url}/streams/$videoId"
            }
        val reply =
            try {
                withTimeoutOrNull(TIMEOUT_MS) {
                    val response = client.get(url) { header("Accept", "application/json") }
                    response.status.value to response.bodyAsText()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            } ?: return InstanceAnswer.Unreachable
        val (code, body) = reply
        if (body.length > MAX_RESPONSE_CHARS) return InstanceAnswer.Unreachable
        val base = InstanceBase(instance.url)
        val video =
            try {
                when (instance.kind) {
                    VideoInstanceKind.INVIDIOUS -> json.decodeFromString<InvidiousVideo>(body).toStreams(videoId, base)
                    VideoInstanceKind.PIPED -> json.decodeFromString<PipedVideo>(body).toStreams(videoId, base)
                }
            } catch (_: SerializationException) {
                return if (code in 200..299 || code == 404) InstanceAnswer.NotAnInstance else InstanceAnswer.Refused
            } catch (_: IllegalArgumentException) {
                return InstanceAnswer.NotAnInstance
            }
        if (code !in 200..299) return InstanceAnswer.Refused
        // Android's InstanceVideo.toExtraction: a live stream needs its HLS, anything else both picture and sound.
        val (audio, picture) = video.formats.partition { it.isAudio }
        val playsLive = video.isLive && !video.hlsUrl.isNullOrBlank()
        if (!playsLive && (video.isLive || audio.isEmpty() || picture.isEmpty())) {
            return if (video.title == null) InstanceAnswer.NotAnInstance else InstanceAnswer.NoStreams
        }
        val player = sharedPlayer(video.playerResponse(Clock.System.now().epochSeconds), YouTubeClient.WEB)
        return InstanceAnswer.Streams(player, audio.firstNotNullOfOrNull { it.url }, playsLive)
    }

    /** Whether the server really relays the streams, which its owner can switch off apart from the API. */
    private suspend fun relays(answer: InstanceAnswer.Streams): Boolean {
        val url = answer.relayProbe ?: return answer.liveOnly
        return try {
            withTimeoutOrNull(TIMEOUT_MS) { client.get(url) { header("Range", "bytes=0-1") }.status.isSuccess() } == true
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            false
        }
    }
}
