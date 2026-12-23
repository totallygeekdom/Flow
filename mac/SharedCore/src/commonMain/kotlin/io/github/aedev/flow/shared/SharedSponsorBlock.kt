package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.SponsorBlockAction
import io.github.aedev.flow.data.model.SponsorBlockCategories
import io.github.aedev.flow.data.model.SponsorBlockSegment
import io.github.aedev.flow.data.repository.SponsorBlockRepository
import kotlin.coroutines.cancellation.CancellationException
import io.github.aedev.flow.player.sponsorblock.SponsorBlockActionPolicy
import io.github.aedev.flow.player.sponsorblock.SponsorBlockHandler
import io.github.aedev.flow.ui.components.videoplayer.overlay.findActiveManualSponsorSegment
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class SharedSponsorSegment(
    val uuid: String,
    val category: String,
    val startSeconds: Double,
    val endSeconds: Double,
    /** A highlight: one moment to jump to, not a range. */
    val isPoint: Boolean,
)

/** What one look at the playhead asks the player to do. */
class SharedSponsorTick(
    /** Where to jump to in milliseconds, or -1. */
    val seekToMs: Long,
    /** Category of a segment just skipped, for the "Skipped" message. */
    val skippedCategory: String?,
    /** Category to announce without skipping (the "Notify" action). */
    val noticeCategory: String?,
    /** 1 to mute, 0 to unmute, -1 to leave the sound alone. */
    val mute: Int,
)

/**
 * Android's SponsorBlock for the Mac app: [SponsorBlockHandler] decides what to skip, mute or
 * announce, and the skip button follows Android's rule. Use it from the main thread only.
 */
class SharedSponsorBlock {
    // Unconfined, so what the handler emits is collected before the call that caused it returns.
    private val scope = engineScope("SponsorBlock", Dispatchers.Unconfined)
    private val handler = SponsorBlockHandler(scope)
    private var skipped: String? = null
    private var notice: String? = null
    private var mute = -1
    private val buttonsUsed = mutableSetOf<String>()

    init {
        scope.launch {
            handler.skipEvent.collect {
                val segment = it.segment
                skipped = segment.category
                // As on Android, the recap counts a segment once per video.
                if (it.firstInVideo) {
                    FlowRecap.sponsorSkipped(segment.category, ((segment.endTime - segment.startTime) * 1000).toLong())
                }
            }
        }
        scope.launch { handler.toastEvent.collect { notice = it.category } }
        scope.launch { handler.muteEvent.collect { mute = if (it) 1 else 0 } }
    }

    /** [actions] maps a category to the name of a SponsorBlockAction; missing ones keep Android's default. */
    fun configure(enabled: Boolean, startsOff: Boolean, actions: Map<String, String>) {
        handler.categoryActions = SponsorBlockCategories.all.associateWith { category ->
            actions[category]?.let(SponsorBlockAction::fromString) ?: SponsorBlockCategories.defaultAction(category)
        }
        handler.setStartsOff(startsOff)
        handler.setEnabled(enabled)
    }

    /** The categories a new segment can be given, in Android's order. */
    val submittableCategories: List<String> get() = SponsorBlockCategories.submittable

    /** Android's "Submit segment". [userId] is this install's private SponsorBlock id. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun submit(videoId: String, startSeconds: Float, endSeconds: Float, category: String, userId: String): Boolean =
        submissions.submitSegment(videoId, startSeconds, endSeconds, category, userId)

    private val submissions by lazy { SponsorBlockRepository() }

    fun load(videoId: String) {
        buttonsUsed.clear()
        handler.loadSegments(videoId)
    }

    fun reset() {
        buttonsUsed.clear()
        handler.reset()
    }

    /** The segments to paint on the seek bar. */
    val segments: List<SharedSponsorSegment>
        get() = SponsorBlockActionPolicy.visibleSegments(handler.getSegments(), handler.categoryActions).map(::shared)

    val isOffForVideo: Boolean get() = handler.disabledForCurrentVideo.value

    fun setOffForVideo(off: Boolean, positionMs: Long) = handler.setDisabledForCurrentVideo(off, positionMs)

    fun tick(positionMs: Long): SharedSponsorTick {
        skipped = null
        notice = null
        val seek = handler.checkForSkip(positionMs) ?: -1L
        val result = SharedSponsorTick(seek, skipped, notice, mute)
        mute = -1
        return result
    }

    /** For a seek the viewer makes into an auto-skipped segment: where to land instead, or -1. */
    fun targetForSeek(positionMs: Long): SharedSponsorTick {
        skipped = null
        val seek = handler.skipTargetForSeek(positionMs) ?: -1L
        return SharedSponsorTick(seek, skipped, null, -1)
    }

    /** The segment the skip button is offering at [positionMs], if any. */
    fun buttonSegment(positionMs: Long, ended: Boolean): SharedSponsorSegment? {
        if (!handler.isEnabled || handler.disabledForCurrentVideo.value) return null
        return findActiveManualSponsorSegment(
            handler.getSegments(), positionMs, buttonsUsed, handler.categoryActions, ended, handler.skippedOnce.value,
        )?.let(::shared)
    }

    /** The button was clicked: returns where to jump to, in milliseconds. */
    fun useButton(uuid: String): Long {
        val segment = handler.getSegments().firstOrNull { it.uuid == uuid } ?: return -1L
        buttonsUsed += uuid
        return (segment.endTime * 1000L).toLong()
    }

    /** Stands in for the download store's segments, so tests need no network. */
    internal fun loadForTest(videoId: String, segments: List<SponsorBlockSegment>) =
        handler.loadSegmentsFromList(videoId, segments)

    private fun shared(segment: SponsorBlockSegment) = SharedSponsorSegment(
        segment.uuid, segment.category, segment.startTime.toDouble(), segment.endTime.toDouble(), segment.isPoint,
    )
}
