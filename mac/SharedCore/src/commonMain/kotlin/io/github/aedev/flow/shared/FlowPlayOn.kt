package io.github.aedev.flow.shared

import io.github.aedev.flow.data.repository.YouTubeRepository
import io.github.aedev.flow.shared.compat.R
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.lan.LanSync
import io.github.aedev.flow.sync2.live.ConsentAnswer
import io.github.aedev.flow.sync2.live.ConsentRequest
import io.github.aedev.flow.sync2.live.Handoff
import io.github.aedev.flow.sync2.live.LiveChannel
import io.github.aedev.flow.sync2.live.LiveConsent
import io.github.aedev.flow.sync2.live.LiveDevices
import io.github.aedev.flow.sync2.live.LiveMessage
import io.github.aedev.flow.sync2.live.LocalPlayback
import io.github.aedev.flow.sync2.live.NowPlaying
import io.github.aedev.flow.sync2.live.RemoteChoice
import io.github.aedev.flow.sync2.live.queueWindow
import io.github.aedev.flow.sync2.service.LinkedActions
import io.github.aedev.flow.ui.screens.playon.Elsewhere
import io.github.aedev.flow.ui.screens.playon.PlayOnDevice
import io.github.aedev.flow.ui.screens.playon.PlayOnGroup
import io.github.aedev.flow.ui.screens.playon.PlayOnSession
import io.github.aedev.flow.ui.screens.playon.PlayOnSheet
import io.github.aedev.flow.ui.screens.playon.PlayOnViewModel
import io.github.aedev.flow.ui.screens.playon.playOnRows
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch

/** A video another device names, or one handed to the Mac's player. */
data class PlayOnVideo(
    val id: String,
    val title: String,
    val channel: String,
)

/** What the Mac's player holds now; [videoId] is null when there's nothing another device could play. */
data class PlayOnSnapshot(
    val videoId: String?,
    val title: String,
    val channel: String,
    val positionMs: Long,
    val durationMs: Long,
    val playing: Boolean,
    /** The Mac's output volume, 0 to 100. */
    val volume: Int,
    val queue: List<String>,
    val queueIndex: Int,
)

/** The Mac's player, as "Play on" drives it. The app implements this. */
interface PlayOnPlayer {
    @Throws(Throwable::class, CancellationException::class)
    suspend fun snapshot(): PlayOnSnapshot

    /** Opens the video's page as a tapped link would, after any unlock. False when it couldn't. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun open(video: PlayOnVideo): Boolean

    /** Whether [videoId] has loaded and can be seeked. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun isReady(videoId: String): Boolean

    @Throws(Throwable::class, CancellationException::class)
    suspend fun setQueue(
        videos: List<PlayOnVideo>,
        index: Int,
        startPlayback: Boolean,
    )

    /** The current and next videos of the queue that have no title yet. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun unnamedUpcoming(): List<String>

    @Throws(Throwable::class, CancellationException::class)
    suspend fun name(video: PlayOnVideo)

    @Throws(Throwable::class, CancellationException::class)
    suspend fun play()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun pause()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun seek(positionMs: Long)

    @Throws(Throwable::class, CancellationException::class)
    suspend fun next()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun previous()

    @Throws(Throwable::class, CancellationException::class)
    suspend fun setVolume(percent: Int)

    /** Another device took over: closes the video. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun letGo()
}

/** A row of the sheet's device list. */
data class PlayOnRow(
    val did: String,
    val name: String,
    /** "phone", "tablet", "tv" or "desktop". */
    val kind: String,
    val status: String,
    /** When an offline device was last heard of, which the app words as "Last seen …"; 0 for never. */
    val seenAtMs: Long,
    val playing: Boolean,
    val offline: Boolean,
    /** The checked device: the session's, else this Mac. */
    val active: Boolean,
    val moving: Boolean,
    val failed: Boolean,
)

/** A session as the card and the remote bar show it. */
data class PlayOnShown(
    val did: String,
    /** "Playing on Pixel", "Paused here" and the like. */
    val place: String,
    val deviceKind: String,
    val videoId: String,
    val title: String,
    val by: String,
    val music: Boolean,
    val playing: Boolean,
    val volume: Int,
)

/** A device asking to play here, while the user decides. */
data class PlayOnQuestion(
    val did: String,
    val title: String,
    val body: String,
)

/** Everything the Mac draws of "Play on". */
data class PlayOnState(
    /** Whether the button shows: the group can reach a device. */
    val available: Boolean,
    val rows: List<PlayOnRow>,
    /** Offline devices, folded under "Not available" when [foldOffline]. */
    val offline: List<PlayOnRow>,
    val foldOffline: Boolean,
    val card: PlayOnShown?,
    /** The device the user chose to drive from here. */
    val driving: PlayOnShown?,
    /** Another device playing on its own, offered to play here. */
    val offered: PlayOnShown?,
    val question: PlayOnQuestion?,
    val busy: Boolean,
    val isMoving: Boolean,
    /** Why the last button did nothing; shown for a few seconds. */
    val notice: String? = null,
)

interface PlayOnListener {
    fun changed(state: PlayOnState)

    /** A device just applied something here: "Playing from Pixel". */
    fun controlledBy(message: String)
}

/** The live parts that travel with the local-network sessions, kept as long as the group. */
internal class PlayOnLink(
    val channel: LiveChannel,
    val devices: LiveDevices,
    val nearby: LanSync,
    val consent: LiveConsent,
    val choice: RemoteChoice,
    val actions: LinkedActions,
    val db: LinkedDatabase,
)

/**
 * The Mac's "Play on", on Android's own handoff and sheet logic. Call [close] when the Mac leaves its
 * group. Rows, texts and rules follow Android's PlayOnSheet, PlayOnDeviceList and RemoteMiniBar.
 */
class FlowPlayOn internal constructor(
    private val link: PlayOnLink,
    player: PlayOnPlayer,
    private val listener: PlayOnListener,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val playback = LocalPlayback(player, link.choice, YouTubeRepository())
    private val nowPlaying = NowPlaying(player, link.channel, link.db)
    private val handoff = Handoff(link.channel, link.devices, link.consent, playback, nowPlaying)
    private val model =
        PlayOnViewModel(
            link.actions,
            link.channel,
            link.devices,
            handoff,
            playback,
            nowPlaying,
            link.consent,
            link.choice,
            link.nearby,
            PlayOnSheet(),
        )
    private var watching: Job? = null
    private var last = EMPTY
    private val notice = MutableStateFlow<String?>(null)

    init {
        scope.launch { handoff.run() }
        scope.launch { nowPlaying.run() }
        scope.launch { link.choice.watch(merge(link.devices.devices, link.devices.online)) { link.devices.isOnline(it) } }
        scope.launch { nowPlaying.changes.collect { playback.nameUpcoming() } }
        scope.launch { handoff.controlledBy.collect { listener.controlledBy(text(R.string.play_on_controlled_by, model.nameOf(it))) } }
        scope.launch {
            handoff.refused.collectLatest { (did, reason) ->
                notice.value = missed(model.nameOf(did), reason)
                delay(NOTICE_MS)
                notice.value = null
            }
        }
        scope.launch { combine(states(), notice) { state, said -> state.copy(notice = said) }.collect { if (it != last) listener.changed(it.also { state -> last = state }) } }
    }

    fun close() {
        watching?.cancel()
        scope.cancel()
    }

    /** The app's player changed: video, play state, queue or volume; [seeked] after a seek. */
    fun playerChanged(seeked: Boolean) = nowPlaying.changed(seeked)

    /** While the sheet shows, the devices and this Mac's playback are kept read. */
    fun sheetShown(shown: Boolean) {
        watching?.cancel()
        watching = if (shown) scope.launch { model.watch() } else null
    }

    fun pick(did: String) {
        val device = model.devices.value.firstOrNull { it.did == did }
        pressed("device " + if (device == null) "not listed" else if (device.thisDevice) "this Mac" else "other")
        if (device == null) return
        // Pulling a song here would pause it there and play nothing, until the Mac has music.
        if (device.thisDevice && model.session.value?.now?.music == true) return
        model.playOn(device)
    }

    /** A button or the volume slider of the card: "play", "pause", "next", "previous" or "volume". */
    fun control(
        cmd: String,
        volume: Int,
    ) {
        val session = model.session.value
        pressed(cmd + if (session == null) ", nothing playing" else if (session.device.thisDevice) " here" else " there")
        if (session == null) return
        model.control(session, cmd, vol = volume.takeIf { cmd == "volume" })
    }

    /** A button of the remote bar. */
    fun controlElsewhere(cmd: String) {
        pressed("$cmd on the bar")
        model.controlElsewhere(cmd)
    }

    // A press while an earlier one is unanswered is dropped, as on Android; the log says which it was.
    private fun pressed(what: String) = platformLog("PlayOn: pressed $what" + if (model.busy.value) " (ignored: still waiting)" else "")

    fun driveOffered() {
        model.playingElsewhere.value?.let(model::drive)
    }

    fun playOfferedHere() {
        model.playingElsewhere.value?.takeUnless { it.now.music }?.let(model::playHere)
    }

    fun closeOffered() {
        model.playingElsewhere.value?.let(model::closeHint)
    }

    /** "always", "once" or "decline". */
    fun answer(answer: String) {
        val request = model.consentRequest.value ?: return
        model.answer(
            request,
            when (answer) {
                "always" -> ConsentAnswer.ALWAYS
                "once" -> ConsentAnswer.ONCE
                else -> ConsentAnswer.DECLINE
            },
        )
    }

    // While this Mac drives another device, what the user plays here plays there (Android's PlaybackTarget).

    val isDriving: Boolean get() = link.choice.did.value != null

    fun playThere(
        ids: List<String>,
        index: Int,
    ) {
        val did = link.choice.did.value ?: return
        scope.launch { handoff.play(did, ids, index, music = false) }
    }

    /** "Play next" when [next], else "Add to queue". */
    fun queueThere(
        videoId: String,
        next: Boolean,
    ) {
        val did = link.choice.did.value ?: return
        val now = link.devices.devices.value[did]?.now ?: return
        val queue = now.queue.ifEmpty { listOfNotNull(now.video) }.toMutableList()
        if (next) queue.add((now.index + 1).coerceIn(0, queue.size), videoId) else queue.add(videoId)
        val index = queue.indexOf(now.video).coerceAtLeast(0)
        val window = queueWindow(queue, index)?.first ?: return
        scope.launch { handoff.control(did, "queue", queue = window) }
    }

    /** Something only this Mac can play starts here. */
    fun stopDriving() = link.choice.clear()

    // Android says nothing here; its button just stops spinning.
    private fun missed(
        name: String,
        reason: String?,
    ): String =
        when (reason) {
            null -> "$name didn't answer. Open Flow on it, then try again."
            "declined" -> "$name didn't allow it. Check this Mac under Linked devices on $name."
            else -> "$name couldn't do that."
        }

    private fun states(): Flow<PlayOnState> {
        val sheet =
            combine(model.devices, model.session, model.activeDevice, model.movingTo, model.failed) {
                devices, session, active, moving, failed ->
                Sheet(devices, session, active, moving, failed)
            }
        val others =
            combine(model.elsewhere, model.playingElsewhere, model.consentRequest, link.devices.devices) { driven, offered, request, _ ->
                Triple(driven, offered, request)
            }
        return combine(sheet, others, model.available, model.busy) { it, (driven, offered, request), available, busy ->
            state(it, driven, offered, request, available, busy)
        }
    }

    private class Sheet(
        val devices: List<PlayOnDevice>,
        val session: PlayOnSession?,
        val active: String?,
        val moving: String?,
        val failed: String?,
    )

    private fun state(
        sheet: Sheet,
        driven: Elsewhere?,
        offered: Elsewhere?,
        request: ConsentRequest?,
        available: Boolean,
        busy: Boolean,
    ): PlayOnState {
        val current = sheet.session?.takeIf { it.now.video != null }
        val rows = playOnRows(sheet.devices, sheet.active)

        fun row(device: PlayOnDevice) =
            PlayOnRow(
                did = device.did,
                name = if (device.thisDevice) "This Mac" else device.name,
                kind = device.kind,
                status = status(device, device.did == sheet.moving, device.did == sheet.failed, device.did == current?.device?.did),
                seenAtMs = device.seenAt ?: 0,
                playing = device.group == PlayOnGroup.PLAYING,
                offline = device.group == PlayOnGroup.OFFLINE,
                active = device.did == sheet.active,
                moving = device.did == sheet.moving,
                failed = device.did == sheet.failed,
            )

        return PlayOnState(
            available = available,
            rows = rows.reachable.map(::row),
            offline = rows.offline.map(::row),
            foldOffline = rows.foldOffline,
            card =
                current?.let {
                    shown(it.device.did, place(it.device.thisDevice, it.device.name, it.now), it.device.kind, it.now)
                },
            driving = driven?.let { shown(it.did, text(R.string.play_on_playing_on, it.name), kindOf(it.did), it.now) },
            offered = offered?.let { shown(it.did, text(R.string.play_on_playing_on, it.name), kindOf(it.did), it.now) },
            question =
                request?.let {
                    val name = model.nameOf(it.did)
                    PlayOnQuestion(it.did, text(R.string.play_on_consent_title, name), text(R.string.play_on_consent_body, name))
                },
            busy = busy && sheet.moving == null,
            isMoving = sheet.moving != null,
        )
    }

    private fun kindOf(did: String): String = link.devices.devices.value[did]?.kind ?: "phone"

    private fun shown(
        did: String,
        place: String,
        kind: String,
        now: LiveMessage.Now,
    ) = PlayOnShown(did, place, kind, now.video.orEmpty(), now.title, now.by, now.music, now.state == LiveMessage.PLAYING, now.vol)

    private fun place(
        thisDevice: Boolean,
        name: String,
        now: LiveMessage.Now,
    ): String {
        val playing = now.state == LiveMessage.PLAYING
        return when {
            thisDevice && playing -> R.text(R.string.play_on_playing_here)
            thisDevice -> R.text(R.string.play_on_paused_here)
            playing -> text(R.string.play_on_playing_on, name)
            else -> text(R.string.play_on_paused_on, name)
        }
    }

    /** Android's DeviceStatus line; an offline device's is empty here and worded by the app. */
    private fun status(
        device: PlayOnDevice,
        moving: Boolean,
        failed: Boolean,
        carded: Boolean,
    ): String {
        val title = device.now?.title.orEmpty()
        val playing = device.group == PlayOnGroup.PLAYING
        return when {
            moving -> R.text(R.string.play_on_moving)
            failed -> R.text(R.string.play_on_move_failed)
            playing && carded -> R.text(R.string.play_on_status_playing_short)
            playing -> text(R.string.play_on_status_playing, title)
            device.group == PlayOnGroup.OFFLINE -> ""
            else -> {
                val status =
                    when {
                        device.now?.video == null -> R.text(R.string.play_on_status_ready)
                        carded -> R.text(R.string.play_on_status_paused_short)
                        else -> text(R.string.play_on_status_paused, title)
                    }
                if (device.nearby) text(R.string.play_on_status_nearby, status) else status
            }
        }
    }

    private fun text(
        id: Int,
        argument: String,
    ): String = R.text(id).replace("%1\$s", argument)

    private companion object {
        const val NOTICE_MS = 8_000L
        val EMPTY = PlayOnState(false, emptyList(), emptyList(), false, null, null, null, null, false, false)
    }
}
