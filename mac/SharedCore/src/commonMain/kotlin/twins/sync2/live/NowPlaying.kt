package io.github.aedev.flow.sync2.live

import io.github.aedev.flow.shared.PlayOnPlayer
import io.github.aedev.flow.sync2.data.LinkedDatabase
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Resend `now` this often while playing, so devices that joined late catch up. */
private const val REPEAT_MS = 30_000L

/** The icon other devices show for the Mac. */
fun deviceKind(): String = "desktop"

/**
 * The Mac's twin of Android's NowPlaying: what this Mac plays, told to the group as `now` when the
 * video, state, queue or volume changes, after every seek, and every 30 seconds while playing.
 */
class NowPlaying(
    private val player: PlayOnPlayer,
    private val live: LiveChannel,
    private val db: LinkedDatabase,
) {
    private val lock = Mutex()
    private var last: LiveMessage.Now? = null
    private val told = MutableSharedFlow<Boolean>(extraBufferCapacity = 16, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    val changes: Flow<Unit> = told.map { }

    /** The app's player changed; [seeked] always goes out, however short the seek. */
    fun changed(seeked: Boolean) {
        told.tryEmit(seeked)
    }

    /** Sends `now` until cancelled. */
    suspend fun run() =
        coroutineScope {
            launch {
                publish(force = false)
                told.collect { publish(force = it) }
            }
            while (true) {
                delay(REPEAT_MS)
                if (player.snapshot().playing) publish(force = true)
            }
        }

    private suspend fun publish(force: Boolean) {
        lock.withLock {
            val now = snapshot()
            val previous = last
            // Anything but the position, which moves on by itself; nothing loaded counts once.
            if (!force && previous != null && previous.copy(pos = now.pos) == now) return
            if (live.send(now) != null) last = now
        }
    }

    /** What plays here now. */
    suspend fun snapshot(): LiveMessage.Now {
        val here = player.snapshot()
        val link = db.profiles().linkOf(PROFILE)
        val video = here.videoId ?: return LiveMessage.Now(video = null, link = link)
        val (ids, index) = queueWindow(here.queue, here.queueIndex) ?: (emptyList<String>() to 0)
        return LiveMessage.Now(
            video = video,
            title = here.title,
            by = here.channel,
            link = link,
            pos = here.positionMs.coerceAtLeast(0),
            dur = here.durationMs.coerceAtLeast(0),
            state = if (here.playing) LiveMessage.PLAYING else LiveMessage.PAUSED,
            vol = here.volume.coerceIn(0, 100),
            queue = ids,
            index = index,
        )
    }

    private companion object {
        /** The Mac has one profile, linked under this name (SharedSync). */
        const val PROFILE = "mac"
    }
}
