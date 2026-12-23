// Mac versions of two functions from app/src/main/java/io/github/aedev/flow/utils/FormatUtils.kt
// (that file formats with Android's ICU). The shared feed code writes English, as the app does.
package io.github.aedev.flow.utils

import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.shared.time.platformTimeZoneId
import io.github.aedev.flow.shared.time.platformUtcOffsetSeconds

/** "3 days ago"; "now" for under a minute. Months are 30 days and years 365, as on Android. */
fun formatYouTubeRelativeTime(
    timestampMillis: Long,
    nowMillis: Long = System.currentTimeMillis(),
): String {
    val minutes = (nowMillis - timestampMillis).coerceAtLeast(0L) / 60_000L
    val hours = minutes / 60
    val days = hours / 24
    val (count, unit) =
        when {
            days >= 365 -> days / 365 to "year"
            days >= 30 -> days / 30 to "month"
            days >= 7 -> days / 7 to "week"
            days >= 1 -> days to "day"
            hours >= 1 -> hours to "hour"
            minutes >= 1 -> minutes to "minute"
            else -> return "now"
        }
    return "$count $unit${if (count == 1L) "" else "s"} ago"
}

/** Reads "yyyy-MM-dd", with an optional time and zone, as Android's premiere parser does. */
fun parsePremiereTimestamp(dateString: String): Long? {
    val match = PREMIERE.find(dateString.trim()) ?: return null
    val (date, time, zone) = match.destructured
    val clock = time.ifEmpty { "00:00:00" }.let { if (it.length == 5) "$it:00" else it }
    return try {
        if (zone.isNotEmpty()) {
            kotlin.time.Instant.parse("${date}T$clock$zone").toEpochMilliseconds()
        } else {
            // No zone means this Mac's local time.
            val asUtc = kotlin.time.Instant.parse("${date}T${clock}Z").toEpochMilliseconds()
            asUtc - platformUtcOffsetSeconds(platformTimeZoneId(), asUtc) * 1000L
        }
    } catch (e: IllegalArgumentException) {
        null
    }
}

private val PREMIERE = Regex("""^(\d{4}-\d{2}-\d{2})(?:[T ](\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?))?(Z|[+-]\d{2}(?::?\d{2})?)?""")
