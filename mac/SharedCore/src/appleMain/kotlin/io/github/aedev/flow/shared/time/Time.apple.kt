package io.github.aedev.flow.shared.time

import platform.Foundation.NSDate
import platform.Foundation.NSTimeZone
import platform.Foundation.dateWithTimeIntervalSince1970
import platform.Foundation.localTimeZone
import platform.Foundation.secondsFromGMTForDate
import platform.Foundation.timeZoneWithName

internal actual fun platformTimeZoneId(): String = NSTimeZone.localTimeZone.name

internal actual fun platformUtcOffsetSeconds(id: String, epochMillis: Long): Int {
    val zone = NSTimeZone.timeZoneWithName(id) ?: NSTimeZone.localTimeZone
    return zone.secondsFromGMTForDate(NSDate.dateWithTimeIntervalSince1970(epochMillis / 1000.0)).toInt()
}
