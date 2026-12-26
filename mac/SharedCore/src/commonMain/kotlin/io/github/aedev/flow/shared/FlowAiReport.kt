package io.github.aedev.flow.shared

import io.github.aedev.flow.data.contentfilter.aislist.AiHandle
import io.github.aedev.flow.data.contentfilter.aislist.AiVerdict
import io.github.aedev.flow.data.model.hasLikelyCollaborationByline
import io.github.aedev.flow.innertube.YouTube
import io.ktor.client.HttpClient
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.contentType
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What a report would name: [handle], or why there is none. */
class SharedAiReportCheck(
    val handle: String?,
    /** The page that would name the handle didn't load, as opposed to having none. */
    val lookupFailed: Boolean,
    /** "BLOCK" or "WARN" when the channel is on a list already, else "". */
    val listed: String = "",
)

enum class SharedAiReportResult {
    SENT,
    BUSY,
    RATE_LIMITED,
    REJECTED,
    FAILED,
}

/**
 * Android's "Report AI channel" (AiChannelReporter): sends the channel's handle, the video link
 * and the viewer's submitter name to AiSList, whose reviewers decide. A channel already on the
 * downloaded list is said to be so instead.
 */
object FlowAiReport {
    private const val SUBMIT_URL = "https://api.aisloplist.com"

    /** Where reports go; tests point this at a server of their own. */
    internal var submitUrl = SUBMIT_URL
    private val client by lazy { HttpClient(platformHttpEngine()) }

    /** Whether a byline reads like more than one channel, so the menu offers to pick one. */
    fun looksLikeCollaboration(channelName: String): Boolean = channelName.hasLikelyCollaborationByline()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun check(channelId: String): SharedAiReportCheck {
        val handle =
            if (!channelId.startsWith("UC")) {
                channelId.takeIf { it.startsWith('@') }?.let(AiHandle::forReport)
            } else {
                val page = YouTube.channelLanding(channelId).getOrNull() ?: return SharedAiReportCheck(null, true)
                page.header?.handle?.let(AiHandle::forReport)
            }
        handle ?: return SharedAiReportCheck(null, false)
        val listed = FlowAiList.repository.listing(channelId, handle)
        return SharedAiReportCheck(handle, false, listed.takeIf { it != AiVerdict.NONE }?.name.orEmpty())
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun submit(handle: String, videoId: String, name: String): SharedAiReportResult {
        if (name.isBlank()) return SharedAiReportResult.REJECTED
        val body =
            buildJsonObject {
                put("channel_handle", handle)
                put("video_url", "https://youtu.be/$videoId")
                put("username", name.trim())
            }.toString()
        return try {
            val response =
                client.post(submitUrl) {
                    header(HttpHeaders.UserAgent, "Flow")
                    header(HttpHeaders.CacheControl, "no-store")
                    contentType(ContentType.Application.Json)
                    setBody(body)
                }
            result(response.status.value)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            SharedAiReportResult.FAILED
        }
    }

    /** AiSList's answers as its own clients read them; it publishes no API documentation. */
    internal fun result(status: Int): SharedAiReportResult =
        when (status) {
            in 200..299 -> SharedAiReportResult.SENT
            409 -> SharedAiReportResult.BUSY
            429 -> SharedAiReportResult.RATE_LIMITED
            400 -> SharedAiReportResult.REJECTED
            else -> SharedAiReportResult.FAILED
        }
}
