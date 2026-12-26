// The little of java.time and java.util.Date the shared feed code uses.
package io.github.aedev.flow.shared.compat

// Swift would otherwise see this as a second `Duration`.
@OptIn(kotlin.experimental.ExperimentalObjCName::class)
@kotlin.native.ObjCName("FlowCompatDuration")
class Duration private constructor(private val millis: Long) {
    fun toMillis(): Long = millis

    companion object {
        fun ofDays(days: Long) = Duration(days * 86_400_000L)

        fun ofMinutes(minutes: Long) = Duration(minutes * 60_000L)
    }
}

/** java.time.OffsetDateTime, for reading the publish times in RSS feeds. */
class OffsetDateTime private constructor(private val millis: Long) {
    fun toInstant(): Instant = Instant(millis)

    class Instant(private val millis: Long) {
        fun toEpochMilli(): Long = millis
    }

    companion object {
        fun parse(text: String): OffsetDateTime =
            try {
                OffsetDateTime(kotlin.time.Instant.parse(text).toEpochMilliseconds())
            } catch (e: IllegalArgumentException) {
                throw DateTimeParseException(e.message ?: text)
            }
    }
}

class DateTimeParseException(message: String) : RuntimeException(message)

/** java.util.Date, only ever printed in a log line. */
// Swift would otherwise see this as a second `Date`.
@OptIn(kotlin.experimental.ExperimentalObjCName::class)
@kotlin.native.ObjCName("FlowCompatDate")
class Date(private val millis: Long) {
    override fun toString(): String = kotlin.time.Instant.fromEpochMilliseconds(millis).toString()
}
