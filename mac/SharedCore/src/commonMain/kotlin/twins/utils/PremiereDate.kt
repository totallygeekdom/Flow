// Mac version of premiereDateText from app/src/main/java/io/github/aedev/flow/utils/FormatUtils.kt
// (that file is mostly Android formatting, so it isn't shared). Same "yyyy-MM-dd HH:mm" output.
package io.github.aedev.flow.utils

import io.github.aedev.flow.shared.time.platformTimeZoneId
import io.github.aedev.flow.shared.time.platformUtcOffsetSeconds

fun premiereDateText(epochMs: Long): String {
    val offsetMs = platformUtcOffsetSeconds(platformTimeZoneId(), epochMs) * 1000L
    val local = epochMs + offsetMs
    val days = local.floorDiv(86_400_000L)
    val minuteOfDay = (local.mod(86_400_000L) / 60_000L).toInt()
    // Civil date from days since 1970-01-01 (Howard Hinnant's algorithm).
    val z = days + 719_468
    val era = z.floorDiv(146_097)
    val doe = z - era * 146_097
    val yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
    val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    val mp = (5 * doy + 2) / 153
    val day = doy - (153 * mp + 2) / 5 + 1
    val month = if (mp < 10) mp + 3 else mp - 9
    val year = yoe + era * 400 + if (month <= 2) 1 else 0
    fun two(n: Long) = n.toString().padStart(2, '0')
    return "$year-${two(month)}-${two(day)} ${two((minuteOfDay / 60).toLong())}:${two((minuteOfDay % 60).toLong())}"
}
