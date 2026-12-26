package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.sync.protocol.CollectionWire
import io.github.aedev.flow.sync2.changes.IncomingBatch
import io.github.aedev.flow.sync2.changes.applyBatches
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.engine.collectGarbage
import io.github.aedev.flow.sync2.linking.rotateEpoch
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import kotlin.coroutines.cancellation.CancellationException

/** The app's library, as records in the form [SharedLibrarySync] takes. */
interface LibraryHost {
    /** What the library holds now, or null when it isn't loaded: nothing is sent or merged then. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun records(): Map<String, List<String>>?

    /** Writes [merged] into the library, saves it, and returns what it now holds; null when it couldn't be saved. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun apply(merged: Map<String, List<String>>): Map<String, List<String>>?
}

/** What one sync did: batches of this library sent, and records taken from other devices. */
data class SyncRunResult(
    val sent: Int,
    val received: Int,
)

/**
 * One sync of a LAN group on what this device holds, after a LAN session has brought the other devices' objects in.
 * It is the LAN part of Android's LinkedSync for a Mac, which has one profile and syncs four collections: what else
 * arrives is read and left alone, and no snapshot of the profile is written, since it wouldn't hold everything.
 */
class SharedSyncRun(
    private val db: LinkedDatabase,
    private val local: LocalStore,
    private val device: MemberSecrets,
    private val library: SharedLibrarySync,
    private val host: LibraryHost,
) {
    private class LibraryUnavailable : Exception()

    /** Null when there is nothing to sync: no group, no linked profile, or no library. */
    suspend fun run(): SyncRunResult? {
        db.groups().group() ?: return null
        if (host.records() == null) return null
        val store = GroupStore(local, null)
        var session = Session.open(db, store, device)
        if (session.removalPending) return null
        val link = db.profiles().links().firstOrNull() ?: return null
        // A device left: start the epoch it never receives before writing anything.
        if (session.state.rotate && !session.state.recoveryDue) {
            if (rotateEpoch(session, device)) db.snapshots().snapshotSoon()
            session = Session.open(db, store, device)
        }
        return try {
            exchange(session, link.link, link.caughtUp)
        } catch (_: LibraryUnavailable) {
            null
        }
    }

    private suspend fun exchange(
        session: Session,
        link: String,
        caughtUp: Boolean,
    ): SyncRunResult {
        var received = 0

        suspend fun route(read: Map<String, List<IncomingBatch>>) {
            for ((_, batches) in read) {
                val mine = batches.filter { it.link == link }
                if (mine.isEmpty()) continue
                applyBatches(db.sent(), link, mine, System.currentTimeMillis(), ::exportRecords, { arrived ->
                    apply(arrived.mapValues { it.value.lines })
                    received += arrived.filterKeys { it in SYNCED }.values.sumOf { it.lines.size }
                })
            }
        }

        if (!caughtUp && session.startReading(link, ::route)) db.profiles().caughtUp(link)
        val sent = session.push(wire(library.export(records())), link)
        val pulled = session.pull(setOf(link, null), ::route)
        session.finish(pulled)
        session.collectGarbage(setOf(link, null))
        return SyncRunResult(sent, received)
    }

    private suspend fun records(): Map<String, List<String>> = host.records() ?: throw LibraryUnavailable()

    private suspend fun apply(incoming: Map<String, List<String>>) {
        val merged = library.merge(records(), incoming)
        if (merged.isEmpty()) return
        // Not saved: stop before reading moves past these records, so the next sync reads them again.
        val written = host.apply(merged) ?: throw LibraryUnavailable()
        library.settle(written, merged)
    }

    private suspend fun exportRecords(keys: Map<String, Set<String>>): Map<String, CollectionWire> =
        wire(library.export(records()).filterKeys { it in keys })

    private fun wire(records: Map<String, List<String>>) = records.mapValues { (_, lines) -> CollectionWire(lines, lines.size, "") }

    private companion object {
        val SYNCED = setOf("watch_history", "playlists", "likes", "subscribed_channels")
    }
}
