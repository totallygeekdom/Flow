// Mac twin of app/src/main/java/io/github/aedev/flow/utils/protobuf/ProtobufWriter.kt.
// java.io.ByteArrayOutputStream is replaced by a small byte buffer. Mirror upstream changes to that file here.
package io.github.aedev.flow.utils.protobuf


class ProtobufWriter {
    private val buffer = GrowableBytes(256)

    fun toByteArray(): ByteArray = buffer.toByteArray()

    fun writeVarint(fieldNumber: Int, value: Long) {
        writeTag(fieldNumber, WIRE_VARINT)
        writeRawVarint(value)
    }

    fun writeInt32(fieldNumber: Int, value: Int) {
        writeVarint(fieldNumber, value.toLong())
    }

    fun writeInt64(fieldNumber: Int, value: Long) {
        writeVarint(fieldNumber, value)
    }

    fun writeBool(fieldNumber: Int, value: Boolean) {
        writeVarint(fieldNumber, if (value) 1L else 0L)
    }

    fun writeBytes(fieldNumber: Int, value: ByteArray) {
        writeTag(fieldNumber, WIRE_LENGTH_DELIMITED)
        writeRawVarint(value.size.toLong())
        buffer.write(value)
    }

    fun writeString(fieldNumber: Int, value: String) {
        writeBytes(fieldNumber, value.encodeToByteArray())
    }

    fun writeMessage(fieldNumber: Int, builder: ProtobufWriter.() -> Unit) {
        val nested = ProtobufWriter()
        nested.builder()
        writeBytes(fieldNumber, nested.toByteArray())
    }

    fun writeFixed32(fieldNumber: Int, value: Int) {
        writeTag(fieldNumber, WIRE_FIXED32)
        buffer.write(value and 0xFF)
        buffer.write((value shr 8) and 0xFF)
        buffer.write((value shr 16) and 0xFF)
        buffer.write((value shr 24) and 0xFF)
    }

    fun writeFixed64(fieldNumber: Int, value: Long) {
        writeTag(fieldNumber, WIRE_FIXED64)
        for (i in 0 until 8) {
            buffer.write(((value shr (i * 8)) and 0xFF).toInt())
        }
    }

    fun writeFloat(fieldNumber: Int, value: Float) {
        writeFixed32(fieldNumber, value.toBits())
    }

    fun writeRawBytes(data: ByteArray) {
        buffer.write(data)
    }

    private fun writeTag(fieldNumber: Int, wireType: Int) {
        writeRawVarint(((fieldNumber shl 3) or wireType).toLong())
    }

    private fun writeRawVarint(value: Long) {
        var v = value
        while (v and 0x7FL.inv() != 0L) {
            buffer.write(((v.toInt() and 0x7F) or 0x80))
            v = v ushr 7
        }
        buffer.write(v.toInt() and 0x7F)
    }

    companion object {
        const val WIRE_VARINT = 0
        const val WIRE_FIXED64 = 1
        const val WIRE_LENGTH_DELIMITED = 2
        const val WIRE_FIXED32 = 5

        fun encode(builder: ProtobufWriter.() -> Unit): ByteArray {
            val writer = ProtobufWriter()
            writer.builder()
            return writer.toByteArray()
        }
    }
}

/** The parts of ByteArrayOutputStream that ProtobufWriter uses. */
private class GrowableBytes(capacity: Int) {
    private var bytes = ByteArray(capacity)
    private var count = 0

    fun write(byte: Int) {
        ensure(1)
        bytes[count++] = byte.toByte()
    }

    fun write(data: ByteArray) {
        ensure(data.size)
        data.copyInto(bytes, count)
        count += data.size
    }

    fun toByteArray(): ByteArray = bytes.copyOf(count)

    private fun ensure(extra: Int) {
        if (count + extra > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, count + extra))
    }
}
