// Stand-ins for java.lang pieces the Android YouTube code calls. The portability step in
// build.gradle.kts adds the imports for these automatically.
package io.github.aedev.flow.shared.compat

import kotlin.time.TimeSource

object System {
    private val start = TimeSource.Monotonic.markNow()

    fun currentTimeMillis(): Long = kotlin.time.Clock.System.now().toEpochMilliseconds()

    fun nanoTime(): Long = start.elapsedNow().inWholeNanoseconds

    fun arraycopy(from: ByteArray, fromIndex: Int, to: ByteArray, toIndex: Int, length: Int) {
        from.copyInto(to, toIndex, fromIndex, fromIndex + length)
    }
}

class Charset internal constructor(private val charsetName: String) {
    fun name(): String = charsetName

    override fun toString(): String = charsetName
}

object Charsets {
    val UTF_8 = Charset("UTF-8")
    val US_ASCII = Charset("US-ASCII")
    val ISO_8859_1 = Charset("ISO-8859-1")
}

/** UTF-8, or ISO-8859-1 (one byte per character); US-ASCII is a subset of both. */
fun String.toByteArray(): ByteArray = encodeToByteArray()

fun String.toByteArray(charset: Charset): ByteArray =
    if (charset === Charsets.ISO_8859_1) ByteArray(length) { this[it].code.toByte() } else encodeToByteArray()

fun ByteArray.toString(charset: Charset): String = String(this, 0, size, charset)

@Suppress("FunctionName")
fun String(bytes: ByteArray, charset: Charset): String = String(bytes, 0, bytes.size, charset)

@Suppress("FunctionName")
fun String(bytes: ByteArray, offset: Int, length: Int, charset: Charset): String =
    if (charset === Charsets.ISO_8859_1) {
        buildString(length) { for (i in offset until offset + length) append((bytes[i].toInt() and 0xff).toChar()) }
    } else {
        bytes.decodeToString(offset, offset + length)
    }

/** Java's synchronized(lock) { }: one process-wide recursive lock, which is coarse but safe. */
inline fun <T> synchronized(lock: Any, block: () -> T): T {
    globalLock()
    try {
        return block()
    } finally {
        globalUnlock()
    }
}

@PublishedApi internal expect fun globalLock()

@PublishedApi internal expect fun globalUnlock()

// Ktor's engines throw kotlinx.io's IOException (java.io's on the JVM, DarwinHttpRequestException on
// the Mac), so the stand-in must be that type for InnerTubeRetry to retry a dropped connection.
typealias IOException = kotlinx.io.IOException

open class InterruptedIOException(message: String? = null) : IOException(message)

class SocketTimeoutException(message: String? = null) : InterruptedIOException(message)

class UnknownHostException(message: String? = null) : IOException(message)

class ConnectException(message: String? = null) : IOException(message)

class NoRouteToHostException(message: String? = null) : IOException(message)

class ProtocolException(message: String? = null) : IOException(message)

class SSLException(message: String? = null) : IOException(message)

/** Compose stability annotations; they mean nothing outside Compose. */
annotation class Immutable

annotation class Stable

/** `java.util.Optional`, for the things Android's DI may or may not bind. The Mac binds none. */
class Optional<T : Any> private constructor(private val value: T?) {
    fun orElse(other: T?): T? = value ?: other

    companion object {
        fun <T : Any> empty(): Optional<T> = Optional(null)
    }
}
