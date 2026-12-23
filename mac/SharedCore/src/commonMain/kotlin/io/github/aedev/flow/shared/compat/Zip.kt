// Stand-ins for java.util.zip. zlib does the compressing on both platforms.
package io.github.aedev.flow.shared.compat

/** A raw deflate stream (no zlib or gzip wrapper) of [data]. */
internal expect fun platformRawDeflate(data: ByteArray): ByteArray

/** Inflates one raw deflate stream; throws [DataFormatException] on a damaged one. */
internal expect class RawInflater() {
    fun setInput(bytes: ByteArray, offset: Int, length: Int)

    fun inflate(buffer: ByteArray): Int

    fun finished(): Boolean

    val remaining: Int

    fun end()
}

class DataFormatException(message: String? = null) : Exception(message)

/** `java.util.zip.Inflater`, raw streams only. */
class Inflater(nowrap: Boolean) {
    init {
        require(nowrap) { "Only raw deflate streams" }
    }

    private val raw = RawInflater()

    fun setInput(bytes: ByteArray, offset: Int, length: Int) = raw.setInput(bytes, offset, length)

    fun inflate(buffer: ByteArray): Int = raw.inflate(buffer)

    fun finished(): Boolean = raw.finished()

    val remaining: Int get() = raw.remaining

    fun end() = raw.end()
}

/** `java.util.zip.CRC32`. */
class CRC32 {
    private var crc = -1

    val value: Long get() = crc.inv().toLong() and 0xffff_ffffL

    fun update(bytes: ByteArray, offset: Int = 0, length: Int = bytes.size) {
        for (i in offset until offset + length) crc = TABLE[(crc xor bytes[i].toInt()) and 0xff] xor (crc ushr 8)
    }

    private companion object {
        val TABLE =
            IntArray(256) { n ->
                var c = n
                repeat(8) { c = if (c and 1 == 1) (c ushr 1) xor 0xedb88320.toInt() else c ushr 1 }
                c
            }
    }
}

/** `java.util.zip.GZIPOutputStream` over a byte buffer: one member, written when it closes. */
class GZIPOutputStream(private val out: ByteArrayOutputStream) : AutoCloseable {
    private val content = ByteArrayOutputStream()

    fun write(bytes: ByteArray) = content.write(bytes)

    override fun close() {
        val data = content.toByteArray()
        val crc = CRC32().also { it.update(data) }.value.toInt()
        out.write(byteArrayOf(0x1f, 0x8b.toByte(), 8, 0, 0, 0, 0, 0, 0, 0))
        out.write(platformRawDeflate(data))
        for (word in intArrayOf(crc, data.size)) repeat(4) { out.write(word ushr (8 * it)) }
    }
}
