package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.player.AbandonedVideoSkips
import io.github.aedev.flow.player.PlaybackQueueController
import io.github.aedev.flow.player.QueueAddOutcome
import io.github.aedev.flow.player.RemovedQueueEntry
import io.github.aedev.flow.ui.screens.player.state.PlayerNavigationHistory
import io.github.aedev.flow.ui.screens.player.state.hasVisibleQueue
import io.github.aedev.flow.ui.screens.player.state.nextQueueVideo

/** What adding a video to the queue did. */
enum class SharedQueueAdd {
    /** Added to the queue that was there. */
    INSERTED,

    /** The playing video and the new one became a queue. */
    CREATED,

    /** Nothing was playing, so the queue is now this one video and it should start. */
    START,
}

/** A removed video, kept so that removing it can be undone. */
class SharedQueueRemoval internal constructor(internal val entry: RemovedQueueEntry) {
    val id: String get() = entry.video.id
}

/**
 * Android's video queue for the Mac app: [PlaybackQueueController] decides the order and what plays
 * next, [AbandonedVideoSkips] how many dead videos in a row it may pass, and
 * [PlayerNavigationHistory] what Previous goes back to without a queue.
 *
 * The queue only needs a video's id, so ids are all that cross over; the Mac app keeps the videos.
 * Use it from the main thread only.
 */
class SharedQueue {
    private val queue = PlaybackQueueController()
    private val skips = AbandonedVideoSkips()
    private val history = PlayerNavigationHistory()

    val ids: List<String> get() = queue.videos.value.map { it.id }
    val currentIndex: Int get() = queue.currentIndex
    val currentId: String? get() = queue.currentVideo?.id
    val title: String? get() = queue.title
    val isEmpty: Boolean get() = queue.isEmpty
    val isLooping: Boolean get() = queue.loopEnabled
    val isShuffled: Boolean get() = queue.shuffleEnabled
    val hasNext: Boolean get() = queue.hasNext
    val hasPrevious: Boolean get() = queue.hasPrevious
    val remainingAfterCurrent: Int get() = queue.remainingAfterCurrent
    val generation: Int get() = queue.generation

    /** The index that plays next, or -1 at the end of what has loaded. */
    val nextIndex: Int get() = queue.nextIndex() ?: -1

    /** Whether the queue is worth showing: a named one always, an unnamed one from its second video. */
    val isVisible: Boolean get() = hasVisibleQueue(queue.title, queue.size)

    /** The index the "Next" card shows, or -1 at the end. */
    val nextShownIndex: Int get() = nextQueueVideo(queue.videos.value, queue.currentIndex, queue.loopEnabled)?.index ?: -1

    /** Later videos of the queue's playlist are still to be loaded. */
    var morePending: Boolean
        get() = queue.morePending
        set(value) {
            queue.morePending = value
        }

    /** Replaces the queue. Returns the id to start with, or null when [ids] is empty. */
    fun setQueue(ids: List<String>, startIndex: Int, title: String?, shuffle: Boolean): String? =
        queue.setQueue(ids.map(::queued), startIndex, title, shuffle)?.id

    fun moveTo(index: Int): String? = queue.moveTo(index)?.id

    fun movePrevious(): String? = queue.movePrevious()?.id

    fun addNext(id: String, playingId: String?): SharedQueueAdd = added(queue.addNext(queued(id), playingId?.let(::queued)), id)

    fun append(id: String, playingId: String?): SharedQueueAdd = added(queue.append(queued(id), playingId?.let(::queued)), id)

    /** Adds the next page of the playlist. Returns how many videos joined. */
    fun appendPage(generation: Int, ids: List<String>): Int = queue.appendPage(generation, ids.map(::queued))

    fun removeAt(index: Int): SharedQueueRemoval? = queue.removeAt(index)?.let(::SharedQueueRemoval)

    fun restore(removal: SharedQueueRemoval): Boolean = queue.restore(removal.entry)

    fun move(fromIndex: Int, toIndex: Int): Boolean = queue.move(fromIndex, toIndex)

    fun setLooping(enabled: Boolean) = queue.setLoopEnabled(enabled)

    fun setShuffled(enabled: Boolean): Boolean = queue.setShuffleEnabled(enabled)

    fun clear() = queue.clear()

    /** Whether the queue moved to this video by itself, in which case it starts from the beginning. */
    fun isReachedByAdvance(id: String): Boolean = queue.isReachedByAdvance(id)

    /** Whether to pass over a video that can't be played. Stops after two in a row. */
    fun trySkipAbandoned(): Boolean = skips.trySkip(queue.hasNext)

    fun onPlaybackStarted() = skips.onPlaybackStarted()

    val canGoBackInHistory: Boolean get() = history.canGoPrevious

    fun recordOpened(id: String) = history.push(id)

    fun previousInHistory(): String? = history.previous()

    fun clearHistory() = history.clear()

    private fun added(outcome: QueueAddOutcome, id: String): SharedQueueAdd =
        when (outcome) {
            QueueAddOutcome.Inserted -> SharedQueueAdd.INSERTED
            QueueAddOutcome.QueueCreated -> SharedQueueAdd.CREATED
            QueueAddOutcome.NoActiveQueue -> {
                queue.setQueue(listOf(queued(id)), 0, title = null)
                SharedQueueAdd.START
            }
        }

    private fun queued(id: String) =
        Video(
            id = id,
            title = "",
            channelName = "",
            channelId = "",
            thumbnailUrl = "",
            duration = 0,
            viewCount = 0L,
            uploadDate = "",
        )
}
