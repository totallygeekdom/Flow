package io.github.aedev.flow.sync2.live

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.repository.YouTubeRepository
import io.github.aedev.flow.shared.PlayOnPlayer
import io.github.aedev.flow.shared.PlayOnVideo
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.withTimeoutOrNull

/** A handed-off video that hasn't loaded by then didn't start. */
private const val START_MS = 20_000L
private const val READY_CHECK_MS = 200L

/**
 * The Mac's twin of Android's LocalPlayback: what a handoff or a remote control does to the Mac's
 * player. Music mode comes last on the Mac, so a music session is refused rather than played as video.
 */
class LocalPlayback(
    private val player: PlayOnPlayer,
    private val choice: RemoteChoice,
    private val youtube: YouTubeRepository,
) {
    private val songs = MutableSharedFlow<Unit>()

    /** Never emits: no music starts here yet. */
    val musicStarted: SharedFlow<Unit> = songs.asSharedFlow()

    suspend fun start(
        play: LiveMessage.Play,
        known: LiveMessage.Now? = null,
    ): String? {
        choice.clear()
        if (play.music) return "unavailable"
        val about = known?.takeIf { it.video == play.video }
        if (!player.open(videoOf(play.video, about))) return "busy"
        withTimeoutOrNull(START_MS) {
            while (!player.isReady(play.video)) delay(READY_CHECK_MS)
        } ?: return "unavailable"
        // The sender's queue goes around the video already playing, which goes on where it is.
        if (play.queue.size > 1) player.setQueue(play.queue.map { videoOf(it, about) }, play.index, startPlayback = false)
        player.seek(play.pos)
        // Android's player starts a video by opening it; one the Mac already holds paused has to be told.
        if (play.state == LiveMessage.PLAYING) player.play() else player.pause()
        nameUpcoming()
        return null
    }

    /** Lets go once another device has taken over. */
    suspend fun release() = player.letGo()

    /** Applies [cmd]; returns why it couldn't, or null. */
    suspend fun command(cmd: LiveMessage.Cmd): String? {
        when (cmd.cmd) {
            "play" -> player.play()
            "pause" -> player.pause()
            "seek" -> player.seek(cmd.pos ?: return "invalid")
            "next" -> player.next()
            "previous" -> player.previous()
            "volume" -> player.setVolume((cmd.vol ?: return "invalid").coerceIn(0, 100))
            "queue" -> queue(cmd.queue ?: return "invalid")
            else -> return "invalid"
        }
        return null
    }

    /** Replaces the queue around what plays; a video not in the new queue gives way to its start. */
    private suspend fun queue(ids: List<String>) {
        val index = ids.indexOf(player.snapshot().videoId)
        player.setQueue(ids.map { videoOf(it, null) }, index.coerceAtLeast(0), startPlayback = index < 0)
        nameUpcoming()
    }

    /** Names the videos of a handed-over queue as they come up to play, as Android does. */
    suspend fun nameUpcoming() {
        for (id in player.unnamedUpcoming()) {
            val found = youtube.refreshVideoMetadata(Video(id, "", "", "", thumbnail(id), 0, 0, uploadDate = "")) ?: continue
            player.name(PlayOnVideo(id, found.title, found.channelName))
        }
    }

    private fun videoOf(
        id: String,
        about: LiveMessage.Now?,
    ): PlayOnVideo {
        val known = about?.takeIf { it.video == id }
        return PlayOnVideo(id, known?.title.orEmpty(), known?.by.orEmpty())
    }

    private fun thumbnail(id: String) = "https://i.ytimg.com/vi/$id/hqdefault.jpg"
}
