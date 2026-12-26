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

/** `java.nio.ByteBuffer`, for reading little-endian floats out of a resource. */
class ByteBuffer private constructor(private val bytes: ByteArray) {
    private var littleEndian = false

    fun order(order: ByteOrder): ByteBuffer = apply { littleEndian = order == ByteOrder.LITTLE_ENDIAN }

    fun getInt(index: Int): Int {
        var value = 0
        for (i in 0 until 4) {
            val b = bytes[index + if (littleEndian) 3 - i else i].toInt() and 0xFF
            value = (value shl 8) or b
        }
        return value
    }

    fun getFloat(index: Int): Float = Float.fromBits(getInt(index))

    companion object {
        fun wrap(bytes: ByteArray): ByteBuffer = ByteBuffer(bytes)
    }
}

enum class ByteOrder { BIG_ENDIAN, LITTLE_ENDIAN }

/** `androidx.annotation.StringRes`. */
@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY, AnnotationTarget.FIELD, AnnotationTarget.FUNCTION)
annotation class StringRes

/** `context.getString(R.string.x, args…)`: the English text with Android's %1$s places filled. */
fun Context.getString(id: Int, vararg args: Any): String =
    args.foldIndexed(R.text(id)) { index, text, arg -> text.replace("%${index + 1}\$s", arg.toString()) }
