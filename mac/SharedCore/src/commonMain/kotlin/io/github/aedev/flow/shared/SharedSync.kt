package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.data.ConsentRow
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.data.toEntries
import io.github.aedev.flow.sync2.device.SecretSlot
import io.github.aedev.flow.sync2.device.deviceKeys
import io.github.aedev.flow.sync2.device.freshDeviceKeys
import io.github.aedev.flow.sync2.engine.LinkedException
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.lan.LanSync
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.linking.answerShown
import io.github.aedev.flow.sync2.linking.deviceNames
import io.github.aedev.flow.sync2.linking.leaveGroup
import io.github.aedev.flow.sync2.linking.listenOn
import io.github.aedev.flow.sync2.linking.newOffer
import io.github.aedev.flow.sync2.live.LiveChannel
import io.github.aedev.flow.sync2.live.LiveConsent
import io.github.aedev.flow.sync2.live.LiveDevices
import io.github.aedev.flow.sync2.live.RemoteChoice
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.roster.replayRoster
import io.github.aedev.flow.sync2.service.LinkedActions
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import io.github.aedev.flow.utils.LanAddress
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

/** What the pairing screen shows and asks. */
interface PairingScreen {
    /** The code for the phone to scan, as the text of a QR code. */
    fun showCode(qr: String)

    /** Whether the phone shows these same [digits]. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun confirm(digits: String): Boolean
}

/** Another device of the group. */
data class LinkedDevice(
    val id: String,
    val name: String,
    val platform: String,
)

/** Where sync stands, for the screen. [problem] is "removed" once another device took this Mac out of the group. */
data class SyncStatus(
    val devices: List<LinkedDevice>,
    val lastSyncedMs: Long,
    val problem: String?,
)

/**
 * Everything the Mac app needs of device sync. [directory] holds its database and what was synced, and is
 * emptied on leaving; [keys] is where the device's keys are kept, the Keychain in the app. The Mac can join
 * a group by showing a code to a device that is in one, and syncs it over the local network.
 */
class SharedSync(
    private val directory: String,
    private val keys: SecretSlot,
    private val host: LibraryHost,
) {
    private class Stores(
        directory: String,
    ) {
        val db: LinkedDatabase = openLinkedDatabase(File(directory).apply { mkdirs() }.path + "/linked.db")
        val local = LocalStore(File(File(directory), "objects").apply { mkdirs() }, db.held())
        val library = SharedLibrarySync(File(File(directory), "library").path)
    }

    private var stores = Stores(directory)
    private val db get() = stores.db
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var lan: SharedLanSync? = null
    private val guard = Mutex()
    private var pairing: Job? = null
    private var link: PlayOnLink? = null
    private var playOn: FlowPlayOn? = null

    /** "Sync automatically". Off, meetings still carry "Play on" but merge only while [syncNow] runs. */
    var automatic: Boolean = true
    private var syncAskedMs = 0L

    // Swift starts a call on the main thread, and reading, merging and encryption don't belong there.
    private suspend fun <T> offMain(block: suspend () -> T): T = withContext(Dispatchers.Default) { block() }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun isLinked(): Boolean = offMain { db.groups().group() != null }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun status(): SyncStatus = offMain { readStatus() }

    private suspend fun readStatus(): SyncStatus {
        if (!isLinked()) return SyncStatus(emptyList(), 0, null)
        val entries = db.groups().roster().toEntries()
        val state = replayRoster(entries)
        val me = SyncBytes.toHex(deviceKeys(keys).did)
        // Names need the group's keys; without them the devices are still listed.
        val names = runCatching { deviceNames(session()) }.getOrDefault(emptyMap())
        val others =
            state.members
                .filter { (id, member) -> member.role == Role.DEVICE && id != me }
                .keys
                .map { LinkedDevice(it, names[it]?.name.orEmpty(), names[it]?.platform.orEmpty()) }
        val failure = lan?.failure
        val problem =
            when {
                me !in state.members || failure is LinkedException.Removed -> "removed"
                failure != null -> failure.message ?: failure.toString()
                else -> null
            }
        return SyncStatus(others, lan?.lastMetMs ?: 0, problem)
    }

    /** Shows a code and waits for a member of a group to scan it, then joins that group. [cancelPairing] stops waiting. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun pair(
        deviceName: String,
        screen: PairingScreen,
    ) = offMain {
        coroutineScope {
            val job = launch { pair(deviceName, screen, LanAddress.candidates().map { it.ip }) }
            pairing = job
            job.join()
            // Swift can't cancel a Kotlin call, so a cancelled one is reported to it.
            if (job.isCancelled) throw CancellationException("Pairing cancelled")
        }
    }

    fun cancelPairing() {
        pairing?.cancel()
    }

    /** [addresses] are where this Mac can be reached, its local network addresses in the app. */
    internal suspend fun pair(
        deviceName: String,
        screen: PairingScreen,
        addresses: List<String>,
    ) {
        check(!isLinked()) { "This Mac is already linked" }
        // New keys for a new membership, as on Android.
        val device = freshDeviceKeys(keys)
        val offer = newOffer(null, deviceName, listenOn(addresses))
        screen.showCode(offer.qr)
        val welcomed = answerShown(offer, device, DeviceMeta("app", deviceName, "desktop"), null, screen::confirm)
        welcomed.remote(device)
        welcomed.finish(db, stores.local, null, PROFILE)
    }

    /** Serves and says what to advertise, listening on [lastPort] again when it is free; null when not linked. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun start(lastPort: Int): LanService? = offMain { lan()?.start(lastPort) }

    fun stop() {
        lan?.stop()
    }

    /** A `_flow._tcp` service discovery resolved. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun found(
        serviceName: String,
        host: String,
        port: Int,
        tag: String?,
    ) = offMain<Unit> { lan()?.found(serviceName, host, port, tag) }

    /** Takes in what arrived, writes what changed here and dials the devices met before. Null when there was nothing to do. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun syncNow(): SyncRunResult? =
        offMain {
            lan()?.let { lan ->
                syncAskedMs = System.currentTimeMillis()
                val result = lan.syncHere()
                lan.reach()
                result
            }
        }

    /** "Play on" for [player]; null while this Mac isn't linked. It lasts until the Mac leaves the group. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun playOn(
        player: PlayOnPlayer,
        listener: PlayOnListener,
    ): FlowPlayOn? =
        offMain {
            lan()
            guard.withLock { playOn ?: link?.let { FlowPlayOn(it, player, listener).also { made -> playOn = made } } }
        }

    /** Whether [did] may play here and control playback: "ask", "allowed" or "declined". */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun consent(did: String): String =
        offMain {
            when (db.live().consent(did)) {
                true -> "allowed"
                false -> "declined"
                null -> "ask"
            }
        }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun setConsent(
        did: String,
        answer: String,
    ) = offMain {
        when (answer) {
            "allowed" -> db.live().setConsent(ConsentRow(did, true))
            "declined" -> db.live().setConsent(ConsentRow(did, false))
            else -> db.live().clearConsent(did)
        }
    }

    /**
     * Leaves the group and forgets it here: its database, what it holds and what was synced. The library stays.
     * False when no other device could be told, which then still lists this Mac.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun leave(): Boolean = offMain { leaveNow() }

    private suspend fun leaveNow(): Boolean {
        var told = false
        try {
            if (isLinked()) {
                val device = deviceKeys(keys)
                val session = session()
                if (session.state.members.values.count { it.role == Role.DEVICE } > 1) {
                    leaveGroup(session, device)
                    told = lan()?.farewell(session) ?: false
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // A group this Mac can no longer read or was removed from is forgotten all the same.
            println("Leaving the group: $e")
        }
        forget()
        return told
    }

    /** Forgets the group without telling anyone, for when its records can't be trusted any more. */
    private suspend fun forget() {
        stop()
        playOn?.close()
        playOn = null
        link = null
        val idle = lan
        lan = null
        val clear = {
            db.close()
            File(directory).deleteRecursively()
            stores = Stores(directory)
        }
        idle?.whileIdle(clear) ?: clear()
    }

    fun close() {
        stop()
        playOn?.close()
        scope.cancel()
        db.close()
    }

    private suspend fun session(): Session = Session.openForLan(db, GroupStore(stores.local, null), deviceKeys(keys))

    private suspend fun lan(): SharedLanSync? =
        guard.withLock {
            lan ?: if (db.groups().group() == null) {
                null
            } else {
                val device = deviceKeys(keys)
                val run = SharedSyncRun(db, stores.local, device, stores.library, host)
                val linked = playOnLink(device)
                val merges = { automatic || System.currentTimeMillis() - syncAskedMs < ASKED_MS }
                SharedLanSync(db, stores.local, device, run, scope, merges).also {
                    it.live = linked
                    link = linked
                    lan = it
                }
            }
        }

    private fun playOnLink(device: MemberSecrets): PlayOnLink {
        val database = db
        return PlayOnLink(
            LiveChannel(database, { device }, stores.local),
            LiveDevices(),
            LanSync(),
            LiveConsent(database),
            RemoteChoice(),
            LinkedActions(database, stores.local) { device },
            database,
        )
    }

    private companion object {
        /** How long after "Sync now" meetings still merge. */
        const val ASKED_MS = 30_000L

        /** The Mac has one profile. */
        const val PROFILE = "mac"
    }
}
