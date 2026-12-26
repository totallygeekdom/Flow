package io.github.aedev.flow.player.dlna

/** Media3's ChunkIndex, as far as CastPlaylists reads it. Offsets are positions in the whole file. */
class ChunkIndex(
    val sizes: IntArray,
    val offsets: LongArray,
    val durationsUs: LongArray,
) {
    val length: Int get() = sizes.size
}

/** Reads an fMP4 segment index (`sidx` box), which Android leaves to Media3's DashUtil. */
internal object CastSidx {
    /** [bytes] are the stream's index range, which starts at [position] in the file. */
    fun parse(
        bytes: ByteArray,
        position: Long,
    ): ChunkIndex? {
        var box = 0
        while (box + 8 <= bytes.size) {
            val size = unsigned(bytes, box, 4)
            if (size < 8 || box + size > bytes.size) return null
            if (bytes.decodeToString(box + 4, box + 8) == "sidx") return read(bytes, box, box + size.toInt(), position)
            box += size.toInt()
        }
        return null
    }

    private fun read(
        bytes: ByteArray,
        box: Int,
        end: Int,
        position: Long,
    ): ChunkIndex? {
        if (end - box < 32) return null
        // Version 1 carries its two times in 64 bits.
        val wide = if (bytes[box + 8].toInt() == 0) 4 else 8
        val timescale = unsigned(bytes, box + 16, 4)
        if (timescale <= 0) return null
        var at = box + 20
        var time = unsigned(bytes, at, wide)
        at += wide
        var offset = position + end + unsigned(bytes, at, wide)
        at += wide
        if (at + 4 > end) return null
        val count = unsigned(bytes, at + 2, 2).toInt()
        at += 4
        if (count <= 0 || at + count * 12 > end) return null
        val sizes = IntArray(count)
        val offsets = LongArray(count)
        val durations = LongArray(count)
        for (i in 0 until count) {
            val reference = unsigned(bytes, at, 4)
            // A reference to another index rather than to media: YouTube doesn't nest them.
            if (reference >= 0x80000000L) return null
            val duration = unsigned(bytes, at + 4, 4)
            sizes[i] = reference.toInt()
            offsets[i] = offset
            durations[i] = (time + duration) * 1_000_000 / timescale - time * 1_000_000 / timescale
            offset += reference
            time += duration
            at += 12
        }
        return ChunkIndex(sizes, offsets, durations)
    }

    private fun unsigned(
        bytes: ByteArray,
        at: Int,
        count: Int,
    ): Long = (0 until count).fold(0L) { value, i -> (value shl 8) or (bytes[at + i].toLong() and 0xFF) }
}
