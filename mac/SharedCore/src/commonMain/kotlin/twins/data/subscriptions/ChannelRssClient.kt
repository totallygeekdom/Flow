// Twin of app/src/main/java/io/github/aedev/flow/data/subscriptions/ChannelRssClient.kt, with ktor
// in place of OkHttp. The retry, the 404 fallback to the uploads playlist and the timeouts match.
package io.github.aedev.flow.data.subscriptions

import io.github.aedev.flow.shared.compat.IOException
import io.github.aedev.flow.shared.platformHttpEngine
import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay

private class RssResponse(val code: Int, val body: String, val retryAfter: String?)

class ChannelRssClient {
    private val client by lazy {
        HttpClient(platformHttpEngine()) {
            install(HttpTimeout) {
                requestTimeoutMillis = TIMEOUT_MS
                connectTimeoutMillis = TIMEOUT_MS
                socketTimeoutMillis = TIMEOUT_MS
            }
            expectSuccess = false
        }
    }

    /** A test's stand-in for the network; null asks YouTube. */
    internal var transport: (suspend (url: String) -> Pair<Int, String>)? = null

    suspend fun fetch(channelId: String): Result<ChannelRssFeed> {
        val channelFeed = "$CHANNEL_FEED_URL$channelId"
        val first = attempt(channelFeed, channelId)
        if (first.notFound) {
            val uploads = uploadsPlaylistId(channelId) ?: return first.result
            return attempt("$PLAYLIST_FEED_URL$uploads", channelId).result
        }
        val retryAfterMs = first.retryAfterMs ?: return first.result
        delay(retryAfterMs)
        return attempt(channelFeed, channelId).result
    }

    private class Attempt(
        val result: Result<ChannelRssFeed>,
        val retryAfterMs: Long? = null,
        val notFound: Boolean = false,
    )

    private fun uploadsPlaylistId(channelId: String): String? =
        channelId.takeIf { it.startsWith("UC") }?.let { "UU" + it.removePrefix("UC") }

    private suspend fun request(url: String): RssResponse {
        transport?.let { fake ->
            val (code, body) = fake(url)
            return RssResponse(code, body, null)
        }
        val response = client.get(url)
        return RssResponse(response.status.value, response.bodyAsText(), response.headers["Retry-After"])
    }

    private suspend fun attempt(url: String, channelId: String): Attempt =
        try {
            val response = request(url)
            val code = response.code
            when {
                code == 429 || code >= 500 ->
                    Attempt(
                        result = Result.failure(IOException("HTTP $code for channel $channelId")),
                        retryAfterMs = retryDelayMs(response.retryAfter),
                    )

                code !in 200..299 ->
                    Attempt(
                        result = Result.failure(IOException("HTTP $code for channel $channelId")),
                        notFound = code == 404,
                    )

                response.body.isEmpty() -> Attempt(Result.failure(IOException("Empty RSS body for channel $channelId")))

                else -> Attempt(runCatching { ChannelRssParser.parse(response.body) })
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Attempt(Result.failure(e), retryAfterMs = if (e is IOException) DEFAULT_RETRY_DELAY_MS else null)
        }

    private fun retryDelayMs(retryAfterHeader: String?): Long =
        retryAfterHeader?.trim()?.toLongOrNull()?.times(1000L)?.coerceIn(DEFAULT_RETRY_DELAY_MS, MAX_RETRY_DELAY_MS)
            ?: DEFAULT_RETRY_DELAY_MS

    private companion object {
        const val CHANNEL_FEED_URL = "https://www.youtube.com/feeds/videos.xml?channel_id="
        const val PLAYLIST_FEED_URL = "https://www.youtube.com/feeds/videos.xml?playlist_id="
        const val TIMEOUT_MS = 30_000L
        const val DEFAULT_RETRY_DELAY_MS = 1_500L
        const val MAX_RETRY_DELAY_MS = 10_000L
    }
}
