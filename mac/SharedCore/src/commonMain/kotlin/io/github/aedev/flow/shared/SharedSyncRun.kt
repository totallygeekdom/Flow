package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.sync.protocol.CollectionWire
import io.github.aedev.flow.sync2.changes.IncomingBatch
import io.github.aedev.flow.sync2.changes.applyBatches
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.engine.collectGarbage
import io.github.aedev.flow.sync2.engine.push
import io.github.aedev.flow.sync2.linking.deviceNames
import io.github.aedev.flow.sync2.linking.rotateEpoch
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.data.GroupRecord
import io.github.aedev.flow.sync2.device.SecretSlot
import io.github.aedev.flow.sync2.store.StoreException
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
    /** Whether the group's Flow server or WebDAV folder took part. */
    val remote: Boolean = false,
)

/**
 * One sync of the group: on what this device holds, after a LAN session has brought the other devices' objects in,
 * and with the group's Flow server or WebDAV folder when it has one. It is the Mac's part of Android's LinkedSync for a Mac, which has one profile and syncs four library collections and its watch time: what else
 * arrives is read and left alone, and no snapshot of the profile is written, since it wouldn't hold everything.
 */
class SharedSyncRun(
    private val db: LinkedDatabase,
    private val local: LocalStore,
    private val device: MemberSecrets,
    private val library: SharedLibrarySync,
    private val host: LibraryHost,
    /** Where a WebDAV group's login is kept; a LAN group needs none. */
    logins: SecretSlot? = null,
) {
    private val folder = logins?.let(::SharedFolder)

    private class LibraryUnavailable : Exception()

    /**
     * Null when there is nothing to sync: no group, no linked profile, or no library. Throws
     * [StoreException.Network] when the folder is out of reach, after merging what LAN sessions brought.
     */
    suspend fun run(): SyncRunResult? {
        val record = db.groups().group() ?: return null
        if (host.records() == null) return null
        return try {
            sync(record)
        } catch (e: StoreException.LoginRefused) {
            folder?.refused(db)
            throw e
        }
    }

    private suspend fun sync(record: GroupRecord): SyncRunResult? {
        val me = SyncBytes.toHex(device.did)
        val store = groupStore(record, device, local, folder)
        // Without the store, what LAN peers brought is still merged; the store's part waits for the next run.
        val offline =
            try {
                db.groups().setServerCursor(store.download(me, record.serverCursor, objects = true))
                null
            } catch (e: StoreException.Network) {
                e
            }
        val reading = if (offline == null) store else GroupStore(local, null)
        var session = Session.open(db, reading, device)
        if (session.removalPending) {
            if (offline != null) throw offline
            return null
        }
        val link = db.profiles().links().firstOrNull() ?: return null
        // A device left: start the epoch it never receives before writing anything.
        if (session.state.rotate && !session.state.recoveryDue && offline == null) {
            if (rotateEpoch(session, device)) db.snapshots().snapshotSoon()
            store.download(me, record.serverCursor, objects = false)
            session = Session.open(db, reading, device)
        }
        val result =
            try {
                exchange(session, link.link, link.caughtUp)
            } catch (_: LibraryUnavailable) {
                return null
            }
        if (offline != null) throw offline
        if (store.server == null) return result
        val uploaded = store.upload(me, db.groups().group()?.uploaded ?: 0)
        db.groups().setUploaded(uploaded.cursor)
        // Everything else is done; the user still has to hear that this Mac's changes aren't going out.
        uploaded.refused?.let { throw it }
        return result.copy(remote = true)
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
                    received += arrived.filterKeys { it in SYNCED && it != "watch_time" }.values.sumOf { it.lines.size }
                })
            }
        }

        deviceNames(session)[SyncBytes.toHex(device.did)]?.name?.takeIf { it.isNotBlank() }?.let { library.deviceName = it }
        if (!caughtUp && session.startReading(link, ::route)) db.profiles().caughtUp(link)
        val sent = session.push(wire(library.export(records())), link)
        val pulled = session.pull(setOf(link, null), ::route)
        pulled.login?.let { folder?.savePending(it) }
        session.finish(pulled)
        session.collectGarbage(setOf(link, null))
        return SyncRunResult(sent, received)
    }

    private suspend fun records(): Map<String, List<String>> = host.records() ?: throw LibraryUnavailable()

    private suspend fun apply(incoming: Map<String, List<String>>) {
        library.receiveWatchTime(incoming)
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
        val SYNCED = setOf("watch_history", "playlists", "likes", "subscribed_channels", "watch_time")
    }
}
