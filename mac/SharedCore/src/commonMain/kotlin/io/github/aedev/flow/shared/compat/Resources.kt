package io.github.aedev.flow.shared.compat

import kotlin.reflect.KClass

/** `SomeClass::class.java`, for its one use here: reading a bundled resource file. */
class JavaClass internal constructor() {
    /** [path] is absolute within the resources folder, e.g. "/neuro/stop/en.txt". */
    fun getResourceAsStream(path: String): InputStream? = platformResourceBytes(path.removePrefix("/"))?.let(::InputStream)
}

val KClass<*>.java: JavaClass get() = JavaClass()

/** `java.io.InputStream` over bytes already in memory: bundled resources and store files. */
class InputStream internal constructor(private val bytes: ByteArray) : AutoCloseable {
    internal constructor(text: String) : this(text.encodeToByteArray())

    internal val text: String get() = bytes.decodeToString()

    fun readBytes(): ByteArray = bytes

    /** What `URL.readText()` does for a resource. */
    fun readText(): String = text

    override fun close() = Unit
}

class BufferedReader internal constructor(private val text: String) {
    fun <T> useLines(block: (Sequence<String>) -> T): T = block(text.lineSequence())

    fun readText(): String = text

    fun readLines(): List<String> = text.lines()

    private var position = 0

    /** java.io.Reader's two reads, for the Takeout readers. */
    fun read(): Int = if (position < text.length) text[position++].code else -1

    fun read(buffer: CharArray): Int {
        if (position >= text.length) return -1
        val count = minOf(buffer.size, text.length - position)
        text.toCharArray(buffer, 0, position, position + count)
        position += count
        return count
    }
}

@Suppress("UNUSED_PARAMETER")
fun InputStream.bufferedReader(charset: Charset = Charsets.UTF_8): BufferedReader = BufferedReader(text)

/** A file from app/src/main/resources by relative path, or null when there's none. */
internal expect fun platformResourceBytes(path: String): ByteArray?

/** `java.nio.ByteBuffer` over a byte array: numbers in and out, big-endian unless told otherwise. */
class ByteBuffer private constructor(private val bytes: ByteArray, private var position: Int, private val limit: Int) {
    private var littleEndian = false

    fun order(order: ByteOrder): ByteBuffer = apply { littleEndian = order == ByteOrder.LITTLE_ENDIAN }

    private fun read(index: Int, size: Int): Long {
        if (index < 0 || index + size > limit) throw IndexOutOfBoundsException("$size bytes at $index of $limit")
        var value = 0L
        for (i in 0 until size) {
            value = (value shl 8) or (bytes[index + if (littleEndian) size - 1 - i else i].toLong() and 0xff)
        }
        return value
    }

    private fun write(value: Long, size: Int): ByteBuffer {
        if (position + size > limit) throw IndexOutOfBoundsException("$size bytes at $position of $limit")
        for (i in 0 until size) {
            bytes[position + if (littleEndian) i else size - 1 - i] = (value ushr (8 * i)).toByte()
        }
        position += size
        return this
    }

    fun getInt(index: Int): Int = read(index, 4).toInt()

    fun getLong(index: Int): Long = read(index, 8)

    fun getFloat(index: Int): Float = Float.fromBits(getInt(index))

    /** The next int, moving past it; Java's `getInt()`. */
    val int: Int get() = read(position, 4).toInt().also { position += 4 }

    val long: Long get() = read(position, 8).also { position += 8 }

    fun putInt(value: Int): ByteBuffer = write(value.toLong(), 4)

    fun putLong(value: Long): ByteBuffer = write(value, 8)

    fun array(): ByteArray = bytes

    companion object {
        fun wrap(bytes: ByteArray): ByteBuffer = ByteBuffer(bytes, 0, bytes.size)

        fun wrap(bytes: ByteArray, offset: Int, length: Int): ByteBuffer {
            if (offset < 0 || length < 0 || offset + length > bytes.size) throw IndexOutOfBoundsException()
            return ByteBuffer(bytes, offset, offset + length)
        }

        fun allocate(size: Int): ByteBuffer = ByteBuffer(ByteArray(size), 0, size)
    }
}

enum class ByteOrder { BIG_ENDIAN, LITTLE_ENDIAN }

/** `androidx.annotation.StringRes`. */
@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY, AnnotationTarget.FIELD, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY_GETTER)
annotation class StringRes

/** `context.getString(R.string.x, args…)`: the English text with Android's %1$s places filled. */
fun Context.getString(id: Int, vararg args: Any): String =
    args.foldIndexed(R.text(id)) { index, text, arg -> text.replace("%${index + 1}\$s", arg.toString()) }
