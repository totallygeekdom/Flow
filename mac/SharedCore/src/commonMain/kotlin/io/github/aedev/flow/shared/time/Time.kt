package io.github.aedev.flow.shared.time

// Just enough of java.time for YouTubeClient.toContext: the device's time zone id and UTC offset.

class Instant private constructor(val epochMillis: Long) {
    fun atZone(zone: ZoneId): LocalTime = LocalTime(epochMillis + zone.rules.getOffset(this).totalSeconds * 1000L)

    /** The date on a zone's clock, which prints as "2027-01-01" like java.time's. */
    class LocalTime(private val localMillis: Long) {
        fun toLocalDate() = io.github.aedev.flow.shared.compat.LocalDate.ofEpochDay(localMillis.floorDiv(86_400_000L))
    }

    companion object {
        fun now(): Instant = Instant(kotlin.time.Clock.System.now().toEpochMilliseconds())

        fun ofEpochMilli(millis: Long): Instant = Instant(millis)
    }
}

class ZoneId private constructor(val id: String) {
    val rules: Rules get() = Rules(id)

    class Rules(private val id: String) {
        fun getOffset(instant: Instant): Offset = Offset(platformUtcOffsetSeconds(id, instant.epochMillis))
    }

    class Offset(val totalSeconds: Int)

    companion object {
        fun systemDefault(): ZoneId = ZoneId(platformTimeZoneId())
    }
}

/** The device's IANA time zone, e.g. "Europe/Berlin". */
expect fun platformTimeZoneId(): String

/** The offset from UTC, in seconds, of zone [id] at [epochMillis]. */
expect fun platformUtcOffsetSeconds(id: String, epochMillis: Long): Int
