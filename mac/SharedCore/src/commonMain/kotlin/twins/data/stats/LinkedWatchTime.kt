package io.github.aedev.flow.data.stats

import io.github.aedev.flow.data.recommendation.music.MusicStatsStorage
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.LocalDate
import kotlin.uuid.ExperimentalUuidApi
import kotlin.uuid.Uuid
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** One day's time an imported recap already held. */
@Serializable
internal data class ImportedDay(
    val videoMs: Long = 0L,
    val musicMs: Long = 0L,
)

@Serializable
internal data class StoredLinkedTime(
    val ledger: String? = null,
    val days: Map<String, DeviceDayTime> = emptyMap(),
    val imported: Map<String, ImportedDay> = emptyMap(),
)

/**
 * Android's LinkedWatchTime for the Mac: a plain file instead of a DataStore, and no music ledger yet.
 * One difference: a recap imported from a backup that names no ledger (one made before Android 3.1) holds
 * another device's days, so those are not sent back out as this Mac's own.
 */
internal class LinkedWatchTime(
    directory: File,
    private val videoDays: suspend () -> VideoStatsSnapshot,
) {
    private val file = File(directory.apply { mkdirs() }, "flow_linked_watch_time_v1.json")
    private val json = Json { ignoreUnknownKeys = true }
    private val lock = Mutex()

    private fun read(): StoredLinkedTime =
        runCatching { json.decodeFromString(StoredLinkedTime.serializer(), file.readText()) }.getOrDefault(StoredLinkedTime())

    private suspend fun update(change: (StoredLinkedTime) -> StoredLinkedTime): StoredLinkedTime =
        lock.withLock {
            val before = read()
            val after = change(before)
            if (after != before) file.writeText(json.encodeToString(StoredLinkedTime.serializer(), after))
            after
        }

    /** This Mac's ledger id, made the first time it is asked for. */
    @OptIn(ExperimentalUuidApi::class)
    suspend fun ledger(): String = update { if (it.ledger == null) it.copy(ledger = Uuid.random().toString()) else it }.ledger.orEmpty()

    /** Takes [ledger] from a restored backup, so the restored days keep going out under it. */
    suspend fun restoreLedger(ledger: String) {
        update { stored -> stored.copy(ledger = ledger, days = stored.days.filterValues { it.ledger != ledger }, imported = emptyMap()) }
    }

    /** Remembers what a recap imported without a ledger held. */
    suspend fun imported(snapshot: VideoStatsSnapshot) {
        val days = perDay(snapshot).mapKeys { it.key.toString() }.mapValues { ImportedDay(videoMs = it.value) }
        update { it.copy(imported = days) }
    }

    /** This Mac's own days, named [device] and stamped [hlc]. */
    suspend fun ownDays(
        device: String,
        hlc: String,
    ): List<DeviceDayTime> {
        val id = ledger()
        val imported = read().imported
        return ownDeviceDays(id, device, hlc, videoDays(), MusicStatsStorage.SerializableStats()).mapNotNull { day ->
            val held = imported[day.date] ?: return@mapNotNull day
            day.copy(videoMs = (day.videoMs - held.videoMs).coerceAtLeast(0L)).takeIf { it.videoMs > 0L || it.musicMs > 0L }
        }
    }

    /** Keeps [days] from other devices, merged with what it holds. */
    suspend fun receive(days: List<DeviceDayTime>) {
        val own = ledger()
        update { it.copy(days = mergeDeviceDays(it.days, days, own)) }
    }

    /** Every day other devices sent. */
    suspend fun otherDays(): List<DeviceDayTime> {
        val stored = read()
        return stored.days.values.filter { it.ledger != stored.ledger }
    }

    private fun perDay(snapshot: VideoStatsSnapshot) =
        RecapAggregates.dailyTime(snapshot, MusicStatsStorage.SerializableStats(), LocalDate.MIN, LocalDate.MAX)
}
