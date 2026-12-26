package io.github.aedev.flow.shared

import io.github.aedev.flow.player.stream.StoryboardSpec
import io.github.aedev.flow.player.stream.StoryboardTile
import io.github.aedev.flow.ui.components.videoplayer.controls.seekStripFrames

/** Where one preview picture sits on its sheet, in the sheet's pixels. */
class SharedStoryTile(
    val sheetUrl: String,
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
)

/** A frame of the filmstrip and where it starts across the strip. */
class SharedStripFrame(val left: Double, val tile: SharedStoryTile)

/** Android's storyboard reading and filmstrip layout, for the Mac's seek bar. */
class SharedStoryboard(spec: String, durationMs: Long) {
    private val levels = StoryboardSpec.parse(spec, durationMs)

    val isEmpty: Boolean get() = levels.isEmpty()

    /** The picture at [positionMs], from the sheets closest to [targetWidth] pixels wide. */
    fun frame(positionMs: Long, targetWidth: Int): SharedStoryTile? =
        StoryboardSpec.levelFor(levels, targetWidth)?.tileAt(positionMs)?.let(::shared)

    /**
     * The filmstrip with [positionMs] under the playhead at [thumbX]; sizes share one unit,
     * and [targetWidth] picks the sheets.
     */
    fun strip(positionMs: Long, thumbX: Double, width: Double, height: Double, targetWidth: Int): List<SharedStripFrame> {
        val level = StoryboardSpec.levelFor(levels, targetWidth) ?: return emptyList()
        val frameWidth = height * level.thumbnailWidth / level.thumbnailHeight
        return seekStripFrames(
            positionMs, level.intervalMs, level.frameCount,
            thumbX.toFloat(), frameWidth.toFloat(), width.toFloat(),
        ).mapNotNull { frame ->
            level.tileAt(frame.positionMs)?.let { SharedStripFrame(frame.leftPx.toDouble(), shared(it)) }
        }
    }

    private fun shared(tile: StoryboardTile) =
        SharedStoryTile(tile.sheetUrl, tile.left, tile.top, tile.width, tile.height)
}
