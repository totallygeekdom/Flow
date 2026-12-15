// Stand-ins for java.lang pieces the Android YouTube code calls. The portability step in
// build.gradle.kts adds the imports for these automatically.
package io.github.aedev.flow.shared.compat

import kotlin.time.TimeSource

object System {
    private val start = TimeSource.Monotonic.markNow()

    fun currentTimeMillis(): Long = kotlin.time.Clock.System.now().toEpochMilliseconds()

    fun nanoTime(): Long = start.elapsedNow().inWholeNanoseconds
}

class Charset internal constructor(val name: String) {
    override fun toString(): String = name
}

object Charsets {
    val UTF_8 = Charset("UTF-8")
    val US_ASCII = Charset("US-ASCII")
    val ISO_8859_1 = Charset("ISO-8859-1")
}

/** UTF-8 only: every charset the YouTube code names is UTF-8 or a subset of it. */
fun String.toByteArray(charset: Charset): ByteArray = encodeToByteArray()

fun ByteArray.toString(charset: Charset): String = decodeToString()

@Suppress("FunctionName")
fun String(bytes: ByteArray, charset: Charset): String = bytes.decodeToString()

@Suppress("FunctionName")
fun String(bytes: ByteArray, offset: Int, length: Int, charset: Charset): String =
    bytes.decodeToString(offset, offset + length)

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

open class IOException(message: String? = null, cause: Throwable? = null) : Exception(message, cause)

open class InterruptedIOException(message: String? = null) : IOException(message)

class SocketTimeoutException(message: String? = null) : InterruptedIOException(message)

class UnknownHostException(message: String? = null) : IOException(message)

/** Compose stability annotations; they mean nothing outside Compose. */
annotation class Immutable

annotation class Stable
