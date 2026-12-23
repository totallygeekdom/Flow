package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.device.SecretSlot
import io.github.aedev.flow.sync2.device.deviceKeys
import io.github.aedev.flow.sync2.device.freshDeviceKeys
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.linking.answerShown
import io.github.aedev.flow.sync2.linking.listenOn
import io.github.aedev.flow.sync2.linking.newOffer
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.roster.replayRoster
import io.github.aedev.flow.sync2.data.toEntries
import io.github.aedev.flow.sync2.store.LocalStore
import io.github.aedev.flow.utils.LanAddress
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

/** What the pairing screen shows and asks. */
interface PairingScreen {
    /** The code for the phone to scan, as the text of a QR code. */
    fun showCode(qr: String)

    /** Whether the phone shows these same [digits]. */
    suspend fun confirm(digits: String): Boolean
}

/**
 * Everything the Mac app needs of device sync. [directory] holds its database and what was synced;
 * [keys] is where the device's keys are kept, the Keychain in the app. The Mac can join a group by
 * showing a code to a device that is in one, and syncs it over the local network.
 */
class SharedSync(
    directory: String,
    private val keys: SecretSlot,
    host: LibraryHost,
) {
    private val db = openLinkedDatabase(File(directory).apply { mkdirs() }.path + "/linked.db")
    private val local = LocalStore(File(File(directory), "objects").apply { mkdirs() }, db.held())
    private val library = SharedLibrarySync(File(File(directory), "library").path)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val host: LibraryHost = host
    private var lan: SharedLanSync? = null

    suspend fun isLinked(): Boolean = db.groups().group() != null

    /** The other devices of the group: their ids. Empty when not linked. */
    suspend fun otherDevices(): List<String> {
        if (!isLinked()) return emptyList()
        val me = SyncBytes.toHex(deviceKeys(keys).did)
        return replayRoster(db.groups().roster().toEntries())
            .members
            .filterValues { it.role == Role.DEVICE }
            .keys
            .filter { it != me }
    }

    /**
     * Shows a code and waits for a member of a group to scan it, then joins that group. Cancelling stops
     * waiting. [addresses] are where this Mac can be reached, by default its local network addresses.
     */
    suspend fun pair(
        deviceName: String,
        screen: PairingScreen,
        addresses: List<String> = LanAddress.candidates().map { it.ip },
    ) {
        check(!isLinked()) { "This Mac is already linked" }
        // New keys for a new membership, as on Android.
        val device = freshDeviceKeys(keys)
        val offer = newOffer(null, deviceName, listenOn(addresses))
        screen.showCode(offer.qr)
        val welcomed = answerShown(offer, device, DeviceMeta("app", deviceName, "desktop"), null, screen::confirm)
        welcomed.remote(device)
        welcomed.finish(db, local, null, PROFILE)
    }

    /** Serves and remembers the port to listen on again; null when not linked. */
    suspend fun start(lastPort: Int = 0): LanService? = lan()?.start(lastPort)

    fun stop() {
        lan?.stop()
    }

    /** A `_flow._tcp` service discovery resolved. */
    suspend fun found(
        serviceName: String,
        host: String,
        port: Int,
        tag: String?,
    ) {
        lan()?.found(serviceName, host, port, tag)
    }

    /** Sync now: takes in what arrived, writes what changed here and dials the devices met before. */
    suspend fun syncNow(): SyncRunResult? {
        val lan = lan() ?: return null
        val result = lan.syncHere()
        lan.reach()
        return result
    }

    fun close() {
        stop()
        scope.cancel()
        db.close()
    }

    private suspend fun lan(): SharedLanSync? {
        lan?.let { return it }
        if (!isLinked()) return null
        val device: MemberSecrets = deviceKeys(keys)
        val run = SharedSyncRun(db, local, device, library, host)
        return SharedLanSync(db, local, device, run, scope).also { lan = it }
    }

    private companion object {
        /** The Mac has one profile. */
        const val PROFILE = "mac"
    }
}
