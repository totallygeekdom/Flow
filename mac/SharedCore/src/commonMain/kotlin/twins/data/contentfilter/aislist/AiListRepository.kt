// Twin of AiListRepository. The Mac app holds the switches and hands them over with configure();
// Android's WorkManager schedule is a coroutine here, and the AI music list waits for music mode.
package io.github.aedev.flow.data.contentfilter.aislist

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.engineScope
import kotlin.concurrent.Volatile
import kotlin.time.Clock
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

/** A channel the viewer chose to see despite the list; the name lets Hidden from you show it offline. */
@Serializable
data class AllowedAiChannel(
    val id: String,
    val name: String,
    val handle: String? = null,
)

internal data class AiListSettings(
    val blockEnabled: Boolean = false,
    val warnEnabled: Boolean = false,
    val allowed: List<AllowedAiChannel> = emptyList(),
    val source: AiListSource = AiListSource.DEFAULT,
    val subscribed: Set<String> = emptySet(),
) {
    val isOn: Boolean get() = blockEnabled || warnEnabled
}

private val allowedSerializer = ListSerializer(AllowedAiChannel.serializer())

internal fun decodeAllowedAi(raw: String?): List<AllowedAiChannel> =
    raw?.let { runCatching { aiListJson.decodeFromString(allowedSerializer, it) }.getOrNull() }.orEmpty()

internal fun encodeAllowedAi(channels: List<AllowedAiChannel>): String = aiListJson.encodeToString(allowedSerializer, channels)

class AiListRepository(
    private val scope: CoroutineScope = engineScope("AiList", Dispatchers.Default),
) {
    private val lock = Mutex()
    private var store: AiListStore? = null
    private var index: ChannelHandleIndex? = null
    private var fetcher: ((baseUrl: String) -> AiListFetcher)? = null
    private var sink: AiHideSink = AiHideSink.NONE
    private var settings = AiListSettings()
    private var held: StoredAiList? = null
    private var block = AiListSets.EMPTY
    private var warn = AiListSets.EMPTY
    private var schedule: Job? = null

    @Volatile
    private var matcher: AiListMatcher = AiListMatcher.NONE

    /** Moves whenever the matcher or the stored list changes. */
    val changes = MutableStateFlow(0)

    internal val list: StoredAiList? get() = held

    internal val source: AiListSource get() = settings.source

    fun currentMatcher(): AiListMatcher = matcher

    internal suspend fun open(directory: File, hidden: AiHideSink, fetch: (baseUrl: String) -> AiListFetcher) =
        lock.withLock {
            if (store != null) return@withLock
            store = AiListStore(directory)
            index = ChannelHandleIndex(directory, scope).also { it.load() }
            sink = hidden
            fetcher = fetch
        }

    internal suspend fun configure(next: AiListSettings) =
        lock.withLock {
            val previous = settings
            settings = next
            // A new source starts empty; the old list never filters for it.
            if (previous.source != next.source) hold(null)
            if (held == null && next.isOn) hold(stored())
            rebuild()
            val switchedOn = next.isOn && (!previous.isOn || previous.source != next.source)
            if (!next.isOn) {
                schedule?.cancel()
                schedule = null
            } else if (switchedOn) {
                schedule?.cancel()
                schedule = scope.launch { follow() }
            }
        }

    /** Which list [channelId] or [handle] is on, whatever the switches say; for reporting. */
    internal suspend fun listing(channelId: String, handle: String?): AiVerdict =
        lock.withLock {
            if (held == null) hold(stored())
            if (held == null) return@withLock AiVerdict.NONE
            AiListMatcher(true, true, block, warn, emptySet(), emptySet(), index).verdict(channelId, handle)
        }

    private fun stored(): StoredAiList? =
        store?.load()?.takeIf { (it.source ?: AiListSource.DEFAULT.id) == settings.source.id }

    private fun hold(next: StoredAiList?) {
        held = next
        block = next?.let { AiListSets(it.block.handles.toHashSet(), it.block.ids.toHashSet()) } ?: AiListSets.EMPTY
        warn = next?.let { AiListSets(it.warn.handles.toHashSet(), it.warn.ids.toHashSet()) } ?: AiListSets.EMPTY
    }

    private fun rebuild() {
        val now = settings
        matcher =
            if (!now.isOn) {
                AiListMatcher.NONE
            } else {
                AiListMatcher(
                    blockEnabled = now.blockEnabled,
                    warnEnabled = now.warnEnabled,
                    block = block,
                    warn = warn,
                    exemptChannelIds = now.subscribed + now.allowed.map { it.id },
                    exemptHandles = now.allowed.mapNotNullTo(HashSet()) { it.handle?.let(AiHandle::normalize) },
                    index = index,
                    sink = sink,
                )
            }
        changes.update { it + 1 }
    }

    /** About once a day while a switch is on; a list never downloaded is fetched at once. */
    private suspend fun follow() {
        var retry = FIRST_RETRY_MS
        while (true) {
            val age = lock.withLock { held?.let { Clock.System.now().toEpochMilliseconds() - it.updatedAtMs } }
            if (age != null && age in 0 until CHECK_MS) delay(CHECK_MS - age)
            if (refresh() == AiListOutcome.RETRY) {
                delay(retry)
                retry = (retry * 2).coerceAtMost(CHECK_MS)
            } else {
                retry = FIRST_RETRY_MS
                delay(CHECK_MS)
            }
        }
    }

    /** One update run of the client contract. */
    private suspend fun refresh(): AiListOutcome {
        val (current, target, fetch) =
            lock.withLock { Triple(settings.source, store ?: return AiListOutcome.UP_TO_DATE, fetcher) }
        val get = fetch ?: return AiListOutcome.UP_TO_DATE
        val update = AiListUpdater(get(current.baseUrl), target, current).run()
        lock.withLock {
            if (settings.source == current && update.list != null && update.list !== held) {
                hold(update.list)
                rebuild()
            }
        }
        return update.outcome
    }

    private companion object {
        const val CHECK_MS = 24 * 60 * 60 * 1000L
        const val FIRST_RETRY_MS = 30_000L
    }
}
