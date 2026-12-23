package io.github.aedev.flow.shared

import io.github.aedev.flow.data.contentfilter.aislist.AiHideTally
import io.github.aedev.flow.data.contentfilter.aislist.AiListCrypto
import io.github.aedev.flow.data.contentfilter.aislist.AiListFetcher
import io.github.aedev.flow.data.contentfilter.aislist.AiListMatcher
import io.github.aedev.flow.data.contentfilter.aislist.AiListRepository
import io.github.aedev.flow.data.contentfilter.aislist.AiListResponse
import io.github.aedev.flow.data.contentfilter.aislist.AiListSettings
import io.github.aedev.flow.data.contentfilter.aislist.AiListSource
import io.github.aedev.flow.data.contentfilter.aislist.AiVerdict
import io.github.aedev.flow.data.contentfilter.aislist.AllowedAiChannel
import io.github.aedev.flow.data.contentfilter.aislist.decodeAllowedAi
import io.github.aedev.flow.data.contentfilter.aislist.encodeAllowedAi
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.IOException
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.statement.bodyAsBytes
import io.ktor.http.HttpHeaders
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** A channel, hidden by the list or allowed despite it. */
class SharedAiChannel(
    val id: String,
    val name: String,
)

/** What the settings page and the cards show. */
class SharedAiListState(
    val version: Int,
    /** Channels in the downloaded list, or -1 before the first download. */
    val channelCount: Int,
    val updatedAtMs: Long,
    val hidden: List<SharedAiChannel>,
    /** Channels counted as hidden, including any shown again. */
    val hiddenCount: Int,
    val hiddenSinceMs: Long,
)

/**
 * Android's AI channel filter (AiSList) for the Mac app: downloads and verifies the list, hides or
 * flags channels, and counts what it hid. Feeds ask the same matcher Android's do.
 */
object FlowAiList {
    private val scope = engineScope("AiListState", Dispatchers.Default)
    internal val repository = AiListRepository()
    private var tally: AiHideTally? = null
    private val published = MutableStateFlow(SharedAiListState(0, -1, 0, emptyList(), 0, 0))
    private val allowed = MutableStateFlow<Set<String>>(emptySet())

    internal fun matcher(): AiListMatcher = repository.currentMatcher()

    /** Keeps the list under [directory]. Call once, before [configure]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun start(directory: String, crypto: AiListCrypto) {
        if (tally != null) return
        AiListCrypto.current = crypto
        val context = Context(File(directory))
        val counted = AiHideTally(context, scope).also { tally = it }
        val client = HttpClient(platformHttpEngine())
        repository.open(File(File(directory), "aislist"), counted) { baseUrl -> Fetcher(client, baseUrl) }
        scope.launch {
            var version = 0
            combine(counted.entries, counted.counts, repository.changes, allowed) { entries, counts, _, shownAgain ->
                val list = repository.list
                SharedAiListState(
                    version = ++version,
                    channelCount = list?.channelCount ?: -1,
                    updatedAtMs = list?.updatedAtMs ?: 0,
                    hidden = entries.without(shownAgain).channels.map { SharedAiChannel(it.id, it.name) },
                    hiddenCount = counts.channels,
                    hiddenSinceMs = counts.sinceMs ?: 0,
                )
            }.collect { published.value = it }
        }
    }

    /** The switches as they stand; [allowedJson] is Android's stored allowlist. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun configure(
        blockEnabled: Boolean,
        warnEnabled: Boolean,
        allowedJson: String,
        sourceUrl: String,
        sourceKey: String,
        subscribedIds: List<String>,
    ) {
        val channels = decodeAllowedAi(allowedJson)
        allowed.value = channels.mapTo(HashSet()) { it.id }
        repository.configure(
            AiListSettings(blockEnabled, warnEnabled, channels, AiListSource.from(sourceUrl, sourceKey), subscribedIds.toSet()),
        )
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun nextState(after: Int): SharedAiListState = published.first { it.version > after }

    /** A block-list channel; a hide is counted, as on every Android surface that leaves a video out. */
    fun blocks(channelId: String, channelName: String): Boolean = matcher().blocksChannel(channelId, channelName)

    /** "Suspected AI" on a card. */
    fun warns(channelId: String): Boolean = matcher().verdict(channelId, null) == AiVerdict.WARN

    /** "BLOCK", "WARN" or "" for a channel page's banner. */
    fun verdict(channelId: String, handle: String?): String =
        matcher().verdict(channelId, handle).takeIf { it != AiVerdict.NONE }?.name.orEmpty()

    fun allowedChannels(json: String): List<SharedAiChannel> = decodeAllowedAi(json).map { SharedAiChannel(it.id, it.name) }

    /** The allowlist with this channel added. */
    fun allowing(json: String, id: String, name: String, handle: String?): String =
        encodeAllowedAi(decodeAllowedAi(json).filterNot { it.id == id } + AllowedAiChannel(id, name, handle))

    fun disallowing(json: String, id: String): String = encodeAllowedAi(decodeAllowedAi(json).filterNot { it.id == id })

    /** The host shown for a custom list server, or "" for Flow's own. */
    fun sourceHost(url: String, key: String): String = AiListSource.from(url, key).let { if (it.isDefault) "" else it.host }

    /** An https URL and, if given, an Ed25519 public key. An empty URL goes back to Flow's list. */
    fun isValidSource(url: String, key: String): Boolean =
        url.isBlank() || (AiListSource.normalizeUrl(url) != null && (key.isBlank() || AiListSource.decodeKey(key) != null))

    @Throws(Throwable::class, CancellationException::class)
    suspend fun resetHidden() {
        tally?.reset()
    }

    /** Plain GETs with no identifiers and no query parameters, as the list contract asks. */
    private class Fetcher(
        private val client: HttpClient,
        private val baseUrl: String,
    ) : AiListFetcher {
        override suspend fun get(path: String, etag: String?): AiListResponse =
            try {
                val response =
                    client.get(baseUrl + path) {
                        header(HttpHeaders.UserAgent, "Flow")
                        header(HttpHeaders.CacheControl, "no-store")
                        etag?.let { header(HttpHeaders.IfNoneMatch, it) }
                    }
                val body = if (response.status.value == 200) response.bodyAsBytes() else null
                if (body != null && body.size > MAX_BYTES) throw IOException("$path is over $MAX_BYTES bytes")
                AiListResponse(response.status.value, body, response.headers[HttpHeaders.ETag])
            } catch (error: CancellationException) {
                throw error
            } catch (error: IOException) {
                throw error
            } catch (error: Exception) {
                throw IOException(error.message ?: "request failed")
            }
    }

    private const val MAX_BYTES = 16 * 1024 * 1024
}
