package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.synchronized
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.parameter
import io.ktor.client.statement.bodyAsText
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.coroutines.cancellation.CancellationException

/**
 * Android's OriginalTitleRepository (data/repository): titles in the video's own language, read
 * from oEmbed, the one cheap YouTube response that isn't translated. One answer per video is kept,
 * refusals included, and only a few requests run at once. Mirror upstream changes here.
 */
object FlowOriginalTitles {
    private const val CAPACITY = 1_000
    private const val URL = "https://www.youtube.com/oembed"

    private val client by lazy { HttpClient(platformHttpEngine()) }
    private val permits = Semaphore(4)

    /** Video id to title, "" for a final "none". Answers arrive off the main thread, hence the lock. */
    private val answers = LinkedHashMap<String, String>()
    private val lock = Any()

    private fun answer(videoId: String): String? = synchronized(lock) { answers[videoId] }

    fun cached(videoId: String): String? = answer(videoId)?.ifEmpty { null }

    @Throws(CancellationException::class)
    suspend fun title(videoId: String): String? {
        answer(videoId)?.let { return it.ifEmpty { null } }
        return permits.withPermit {
            answer(videoId)?.let { return@withPermit it.ifEmpty { null } }
            try {
                val response =
                    client.get(URL) {
                        parameter("url", "https://www.youtube.com/watch?v=$videoId")
                        parameter("format", "json")
                    }
                when (response.status.value) {
                    // Embedding turned off, or the video is gone: both are final answers.
                    401, 404 -> store(videoId, "")
                    in 200..299 -> store(videoId, parse(response.bodyAsText()).orEmpty())
                    else -> null
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
        }
    }

    internal fun parse(body: String): String? =
        runCatching { Json.parseToJsonElement(body).jsonObject["title"]?.jsonPrimitive?.content }
            .getOrNull()?.trim()?.takeIf { it.isNotEmpty() }

    private fun store(videoId: String, title: String): String? {
        synchronized(lock) {
            answers[videoId] = title
            if (answers.size > CAPACITY) answers.remove(answers.keys.first())
        }
        return title.ifEmpty { null }
    }
}
