package facade

import io.github.aedev.flow.shared.FlowPlayOn
import io.github.aedev.flow.shared.LibraryHost
import io.github.aedev.flow.shared.PlayOnLink
import io.github.aedev.flow.shared.PlayOnListener
import io.github.aedev.flow.shared.PlayOnPlayer
import io.github.aedev.flow.shared.PlayOnSnapshot
import io.github.aedev.flow.shared.PlayOnState
import io.github.aedev.flow.shared.PlayOnVideo
import io.github.aedev.flow.shared.SharedLanSync
import io.github.aedev.flow.shared.SharedLibrarySync
import io.github.aedev.flow.shared.SharedSyncRun
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync2.emptyDb
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.heldStore
import io.github.aedev.flow.sync2.lan.LanSync
import io.github.aedev.flow.sync2.linking.Code
import io.github.aedev.flow.sync2.linking.DeviceMeta
import io.github.aedev.flow.sync2.linking.addScanned
import io.github.aedev.flow.sync2.linking.answerShown
import io.github.aedev.flow.sync2.linking.createLanGroup
import io.github.aedev.flow.sync2.linking.listenOn
import io.github.aedev.flow.sync2.linking.newOffer
import io.github.aedev.flow.sync2.linking.readCode
import io.github.aedev.flow.sync2.live.LiveChannel
import io.github.aedev.flow.sync2.live.LiveConsent
import io.github.aedev.flow.sync2.live.LiveDevices
import io.github.aedev.flow.sync2.live.RemoteChoice
import io.github.aedev.flow.sync2.newMember
import io.github.aedev.flow.sync2.service.LinkedActions
import io.github.aedev.flow.sync2.store.GroupStore
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout

private const val LINK = "default-link"

/** "Play on" between a made-up phone and Mac over the local network, both on Android's handoff logic. */
class FlowPlayOnTests {
    /** A library that takes [takesMs] to read, as a real one of thousands of records does. */
    private class NoLibrary(var takesMs: Long = 0) : LibraryHost {
        override suspend fun records(): Map<String, List<String>>? {
            delay(takesMs)
            return null
        }

        override suspend fun apply(merged: Map<String, List<String>>): Map<String, List<String>>? = null
    }

    private class Player : PlayOnPlayer {
        var video: String? = null
        var position = 0L
        var playing = false
        var released = false

        override suspend fun snapshot() =
            PlayOnSnapshot(video, video?.let { "Title $it" }.orEmpty(), "Channel", position, 600_000, playing, 50, listOfNotNull(video), 0)

        override suspend fun open(video: PlayOnVideo): Boolean {
            this.video = video.id
            playing = true
            return true
        }

        override suspend fun isReady(videoId: String) = video == videoId

        override suspend fun setQueue(
            videos: List<PlayOnVideo>,
            index: Int,
            startPlayback: Boolean,
        ) = Unit

        override suspend fun unnamedUpcoming() = emptyList<String>()

        override suspend fun name(video: PlayOnVideo) = Unit

        override suspend fun play() {
            playing = true
        }

        override suspend fun pause() {
            playing = false
        }

        override suspend fun seek(positionMs: Long) {
            position = positionMs
        }

        override suspend fun next() = Unit

        override suspend fun previous() = Unit

        override suspend fun setVolume(percent: Int) = Unit

        override suspend fun letGo() {
            released = true
            video = null
            playing = false
        }
    }

    private class Screen : PlayOnListener {
        val state = MutableStateFlow<PlayOnState?>(null)

        override fun changed(state: PlayOnState) {
            this.state.value = state
        }

        override fun controlledBy(message: String) = Unit

        suspend fun until(wanted: (PlayOnState) -> Boolean): PlayOnState = state.first { it != null && wanted(it) }!!
    }

    private class Device(
        scope: TestScope,
        served: CoroutineScope,
    ) {
        val library = NoLibrary()
        val keys = newMember()
        val db = scope.emptyDb()
        val local = heldStore(db)
        private val directory = "build/test-libraries/${Random.nextLong()}".also { File(it).mkdirs() }
        private val run = SharedSyncRun(db, local, keys, SharedLibrarySync(directory), library)
        val player = Player()
        val screen = Screen()
        private val link =
            PlayOnLink(
                LiveChannel(db, { keys }, local),
                LiveDevices(),
                LanSync(),
                LiveConsent(db),
                RemoteChoice(),
                LinkedActions(db, local) { keys },
                db,
            )
        val lan = SharedLanSync(db, local, keys, run, served).also { it.live = link }
        lateinit var playOn: FlowPlayOn

        fun start() {
            playOn = FlowPlayOn(link, player, screen)
        }

        fun stop() {
            playOn.close()
            lan.stop()
        }

        suspend fun session() = Session.open(db, GroupStore(local, null), keys)
    }

    private suspend fun TestScope.paired(served: CoroutineScope): Pair<Device, Device> {
        val phone = Device(this, served)
        val mac = Device(this, served)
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
    fun the_phone_hands_its_video_to_the_mac_once_the_mac_allows_it_and_then_controls_it() =
        runTest {
            val served = CoroutineScope(SupervisorJob())
            val (phone, mac) = paired(served)
            withContext(Dispatchers.Default) {
                try {
                    phone.player.video = "abc"
                    phone.player.position = 42_000
                    phone.player.playing = true
                    phone.start()
                    mac.start()
                    phone.lan.start()
                    val service = mac.lan.start()!!
                    phone.lan.found(service.name, "127.0.0.1", service.port, service.tag)
                    phone.playOn.sheetShown(true)
                    withTimeout(60_000) {
                        val macRow = phone.screen.until { state -> state.rows.any { it.name == "Mac" } }.rows.first { it.name == "Mac" }
                        assertEquals("desktop", macRow.kind)
                        phone.playOn.pick(macRow.did)

                        mac.screen.until { it.question != null }
                        assertEquals(null, mac.player.video)
                        mac.playOn.answer("always")

                        while (!phone.player.released) delay(100)
                        assertEquals("abc", mac.player.video)
                        assertEquals(42_000, mac.player.position)

                        val driving = phone.screen.until { it.driving?.videoId == "abc" }.driving!!
                        assertEquals("Playing on Mac", driving.place)
                        phone.playOn.controlElsewhere("pause")
                        while (mac.player.playing) delay(100)
                    }
                } finally {
                    phone.stop()
                    mac.stop()
                    served.cancel()
                }
            }
        }

    @Test
    fun a_refused_phone_keeps_playing() =
        runTest(timeout = 3.minutes) {
            val served = CoroutineScope(SupervisorJob())
            val (phone, mac) = paired(served)
            withContext(Dispatchers.Default) {
                try {
                    phone.player.video = "abc"
                    phone.player.playing = true
                    phone.start()
                    mac.start()
                    phone.lan.start()
                    val service = mac.lan.start()!!
                    phone.lan.found(service.name, "127.0.0.1", service.port, service.tag)
                    phone.playOn.sheetShown(true)
                    withTimeout(60_000) {
                        val macRow = phone.screen.until { state -> state.rows.any { it.name == "Mac" } }.rows.first { it.name == "Mac" }
                        phone.playOn.pick(macRow.did)
                        mac.screen.until { it.question != null }
                        mac.playOn.answer("decline")
                        phone.screen.until { state -> state.rows.any { it.failed } }
                    }
                    assertEquals("abc", phone.player.video)
                    assertEquals(true, phone.player.playing)
                    assertEquals(null, mac.player.video)
                } finally {
                    phone.stop()
                    mac.stop()
                    served.cancel()
                }
            }
        }

    @Test
    fun the_mac_drives_a_paused_phone_after_their_session_has_closed() =
        runTest(timeout = 3.minutes) {
            val served = CoroutineScope(SupervisorJob())
            val (phone, mac) = paired(served)
            withContext(Dispatchers.Default) {
                try {
                    phone.player.video = "abc"
                    phone.player.playing = true
                    mac.library.takesMs = 40_000
                    phone.start()
                    mac.start()
                    val phoneService = phone.lan.start()!!
                    val service = mac.lan.start()!!
                    phone.lan.found(service.name, "127.0.0.1", service.port, service.tag)
                    mac.playOn.sheetShown(true)
                    withTimeout(160_000) {
                        val row = mac.screen.until { state -> state.rows.any { it.name == "Phone" } }.rows.first { it.name == "Phone" }
                        // Longer than a quiet LAN session stays open.
                        delay(5_000)
                        delay(5_000)
                        phone.player.playing = false
                        phone.playOn.playerChanged(false)
                        delay(5_000)
                        mac.playOn.pick(row.did)
                        mac.screen.until { it.driving?.videoId == "abc" && !it.isMoving }
                        mac.playOn.control("play", 0)
                        phone.screen.until { it.question != null }
                        phone.playOn.answer("always")
                        while (!phone.player.playing) delay(100)
                        delay(5_000)
                        mac.playOn.control("pause", 0)
                        while (phone.player.playing) delay(100)
                        // Taking it back while the Mac holds the same video, paused: the Mac plays it.
                        delay(5_000)
                        mac.player.video = "abc"
                        mac.player.playing = false
                        mac.playOn.playerChanged(false)
                        delay(5_000)
                        mac.playOn.pick(mac.screen.state.value!!.rows.first { it.name == "This Mac" }.did)
                        while (!mac.player.playing) delay(100)
                        mac.screen.until { it.driving == null && !it.isMoving }
                        mac.playOn.pick(row.did)
                        mac.screen.until { it.driving?.videoId == "abc" && !it.isMoving }
                        // The phone goes away, as with Flow closed: the Mac says so.
                        delay(5_000)
                        phone.stop()
                        mac.playOn.control("play", 0)
                        val said = mac.screen.until { it.notice != null }.notice!!
                        assertEquals("Phone didn't answer. Open Flow on it, then try again.", said)
                    }
                } finally {
                    phone.stop()
                    mac.stop()
                    served.cancel()
                }
            }
        }
}
