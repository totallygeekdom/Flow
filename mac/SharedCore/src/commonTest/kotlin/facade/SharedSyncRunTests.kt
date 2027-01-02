package facade

import io.github.aedev.flow.shared.LibraryHost
import io.github.aedev.flow.shared.PairingScreen
import io.github.aedev.flow.shared.SharedSync
import io.github.aedev.flow.sync2.device.SecretSlot
import kotlinx.coroutines.CompletableDeferred
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import io.github.aedev.flow.shared.SharedLanSync
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeout
import io.github.aedev.flow.shared.SharedLibrarySync
import io.github.aedev.flow.shared.SharedSyncRun
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync.canonical.CanonicalWatchHistory
import io.github.aedev.flow.sync.protocol.SyncSerialization
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.emptyDb
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.heldStore
import io.github.aedev.flow.sync2.linking.Code
import io.github.aedev.flow.sync2.linking.addScanned
import io.github.aedev.flow.sync2.linking.answerShown
import io.github.aedev.flow.sync2.linking.createLanGroup
import io.github.aedev.flow.sync2.linking.newOffer
import io.github.aedev.flow.sync2.linking.readCode
import io.github.aedev.flow.sync2.linking.listenOn
import io.github.aedev.flow.sync2.newMember
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.store.GroupStore
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext

private const val LINK = "default-link"

/** A made-up phone and Mac paired into a LAN group as in the app, each then running the sync over what it holds. */
class SharedSyncRunTests {
    internal class Library : LibraryHost {
        var history = emptyMap<String, CanonicalWatchHistory>()
        var loaded = true
        var saves = true

        fun watch(
            id: String,
            at: Long,
        ) {
            history = history + (id to CanonicalWatchHistory(videoId = id, title = "Video $id", watchedAtMs = at, durationSeconds = 100))
        }

        fun ids() = history.keys.sorted()

        override suspend fun records(): Map<String, List<String>>? =
            if (!loaded) null else mapOf("watch_history" to SyncSerialization.encodeWatchHistory(history.values.toList()).lines)

        override suspend fun apply(merged: Map<String, List<String>>): Map<String, List<String>>? {
            if (!saves) return null
            merged["watch_history"]?.let { lines ->
                for (record in SyncSerialization.decodeWatchHistory(lines)) {
                    history = if (record.deleted) history - record.videoId else history + (record.videoId to record)
                }
            }
            return records()
        }
    }

    private inner class Device(scope: TestScope) {
        val keys = newMember()
        val db = scope.emptyDb()
        val local = heldStore(db)
        val library = Library()
        private val directory = "build/test-libraries/${Random.nextLong()}".also { File(it).mkdirs() }
        val run = SharedSyncRun(db, local, keys, SharedLibrarySync(directory), library)

        suspend fun session() = Session.open(db, GroupStore(local, null), keys)

        suspend fun sync() = run.run()

        /** What a LAN session brings: the other's roster and objects. */
        suspend fun hear(other: Device) {
            local.addEntries(other.local.entries())
            for (path in other.local.list(emptyMap()).first) {
                if (local.getObject(path) == null) local.putObject(path, other.local.getObject(path)!!)
            }
        }
    }

    private suspend fun TestScope.paired(): Pair<Device, Device> {
        val phone = Device(this)
        val mac = Device(this)
        createLanGroup(phone.db, phone.local, phone.keys, DeviceMeta("app", "Phone", "android"), LINK)
        phone.db.profiles().choose("phone", LINK, caughtUp = true)
        val offer = newOffer(null, "Mac", listenOn(listOf("127.0.0.1")))
        withContext(Dispatchers.Default) {
            coroutineScope {
                val shown = async { answerShown(offer, mac.keys, DeviceMeta("app", "Mac", "desktop")) { true }.finish(mac.db, mac.local, null, "mac") }
                addScanned(phone.session(), readCode(offer.qr) as Code.New, phone.keys, LINK) { true }
                shown.await()
            }
        }
        return phone to mac
    }

    @Test
    fun a_first_sync_keeps_both_libraries_and_a_later_removal_travels() =
        runTest {
            val (phone, mac) = paired()
            phone.library.watch("fromPhone", 1_000)
            mac.library.watch("fromMac", 2_000)

            phone.sync()
            mac.hear(phone)
            mac.sync()
            phone.hear(mac)
            phone.sync()
            assertEquals(listOf("fromMac", "fromPhone"), mac.library.ids())
            assertEquals(listOf("fromMac", "fromPhone"), phone.library.ids())

            mac.library.history -= "fromPhone"
            mac.sync()
            phone.hear(mac)
            phone.sync()
            assertEquals(listOf("fromMac"), phone.library.ids())
        }

    @Test
    fun nothing_is_taken_as_removed_or_read_while_the_library_cannot_be_used() =
        runTest {
            val (phone, mac) = paired()
            phone.library.watch("fromPhone", 1_000)
            phone.sync()
            mac.hear(phone)

            mac.library.loaded = false
            assertNull(mac.sync())
            mac.library.loaded = true
            mac.library.saves = false
            assertNull(mac.sync())
            mac.library.saves = true
            mac.sync()
            assertEquals(listOf("fromPhone"), mac.library.ids())
        }

    @Test
    fun devices_that_find_each_other_over_the_network_end_up_with_both_libraries() =
        runTest {
            val (phone, mac) = paired()
            phone.library.watch("fromPhone", 1_000)
            mac.library.watch("fromMac", 2_000)
            withContext(Dispatchers.Default) {
                val served = CoroutineScope(SupervisorJob())
                val phoneLan = SharedLanSync(phone.db, phone.local, phone.keys, phone.run, served)
                val macLan = SharedLanSync(mac.db, mac.local, mac.keys, mac.run, served)
                try {
                    phoneLan.start()
                    val service = macLan.start()!!
                    phoneLan.found(service.name, "127.0.0.1", service.port, service.tag)
                    withTimeout(20_000) {
                        while (mac.library.ids() != phone.library.ids() || mac.library.ids().size < 2) delay(100)
                    }
                } finally {
                    phoneLan.stop()
                    macLan.stop()
                    served.cancel()
                }
            }
            assertEquals(listOf("fromMac", "fromPhone"), mac.library.ids())
        }

    @Test
    fun a_taken_port_is_swapped_for_a_free_one() =
        runTest {
            val (_, mac) = paired()
            val (_, other) = paired()
            withContext(Dispatchers.Default) {
                val served = CoroutineScope(SupervisorJob())
                val first = SharedLanSync(other.db, other.local, other.keys, other.run, served)
                val second = SharedLanSync(mac.db, mac.local, mac.keys, mac.run, served)
                try {
                    val taken = first.start()!!.port
                    assertNotEquals(taken, second.start(taken)!!.port)
                } finally {
                    first.stop()
                    second.stop()
                    served.cancel()
                }
            }
        }

    @Test
    fun the_app_facade_pairs_by_showing_a_code_and_then_syncs() =
        runTest {
            val phone = Device(this)
            createLanGroup(phone.db, phone.local, phone.keys, DeviceMeta("app", "Phone", "android"), LINK)
            phone.db.profiles().choose("phone", LINK, caughtUp = true)
            phone.library.watch("fromPhone", 1_000)
            val macLibrary = Library().apply { watch("fromMac", 2_000) }
            withContext(Dispatchers.Default) {
                val slot =
                    object : SecretSlot {
                        var value: String? = null

                        override suspend fun read() = value

                        override suspend fun write(value: String) {
                            this.value = value
                        }
                    }
                val mac = SharedSync("build/test-libraries/${Random.nextLong()}", slot, macLibrary, MemorySlot())
                val served = CoroutineScope(SupervisorJob())
                val phoneLan = SharedLanSync(phone.db, phone.local, phone.keys, phone.run, served)
                try {
                    val code = CompletableDeferred<String>()
                    val screen =
                        object : PairingScreen {
                            override fun showCode(qr: String) {
                                code.complete(qr)
                            }

                            override suspend fun confirm(digits: String) = true
                        }
                    assertFalse(mac.isLinked())
                    coroutineScope {
                        val pairing = async { mac.pair("Mac", screen, listOf("127.0.0.1")) }
                        addScanned(phone.session(), readCode(code.await()) as Code.New, phone.keys, LINK) { true }
                        pairing.await()
                    }
                    assertTrue(mac.isLinked())
                    assertEquals(1, mac.status().devices.size)

                    phoneLan.start()
                    val service = mac.start(0)!!
                    phoneLan.found(service.name, "127.0.0.1", service.port, service.tag)
                    withTimeout(20_000) {
                        while (macLibrary.ids().size < 2 || phone.library.ids().size < 2) delay(100)
                    }

                    val status = mac.status()
                    assertEquals(listOf("Phone"), status.devices.map { it.name })
                    assertEquals(null, status.problem)

                    // Leaving tells the phone, forgets the group here and keeps the library.
                    assertTrue(mac.leave())
                    assertFalse(mac.isLinked())
                    withTimeout(20_000) {
                        while (phone.session().state.members.values.count { it.role == Role.DEVICE } > 1) delay(100)
                    }
                    assertEquals(2, macLibrary.ids().size)
                } finally {
                    phoneLan.stop()
                    served.cancel()
                    mac.close()
                }
            }
        }
}
