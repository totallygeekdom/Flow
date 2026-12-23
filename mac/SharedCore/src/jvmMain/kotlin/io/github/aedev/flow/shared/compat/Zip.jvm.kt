package io.github.aedev.flow.shared.compat

import java.util.zip.Deflater

internal actual fun platformRawDeflate(data: ByteArray): ByteArray {
    val deflater = Deflater(Deflater.DEFAULT_COMPRESSION, true)
    try {
        deflater.setInput(data)
        deflater.finish()
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (!deflater.finished()) out.write(buffer, 0, deflater.deflate(buffer))
        return out.toByteArray()
    } finally {
        deflater.end()
    }
}

internal actual class RawInflater {
    private val inflater = java.util.zip.Inflater(true)

    actual fun setInput(bytes: ByteArray, offset: Int, length: Int) = inflater.setInput(bytes, offset, length)

    actual fun inflate(buffer: ByteArray): Int =
        try {
            inflater.inflate(buffer)
        } catch (e: java.util.zip.DataFormatException) {
            throw DataFormatException(e.message)
        }

    actual fun finished(): Boolean = inflater.finished()

    actual val remaining: Int get() = inflater.remaining

    actual fun end() = inflater.end()
}
