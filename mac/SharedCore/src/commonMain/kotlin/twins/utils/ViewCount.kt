// Mac version of formatViewCount from app/src/main/java/io/github/aedev/flow/utils/FormatUtils.kt,
// which formats with Android's ICU. English short form: 1.2K, 34M.
package io.github.aedev.flow.utils

import kotlin.math.roundToLong

fun formatViewCount(count: Long): String {
    val (unit, suffix) =
        when {
            count >= 1_000_000_000L -> 1_000_000_000L to "B"
            count >= 1_000_000L -> 1_000_000L to "M"
            count >= 1_000L -> 1_000L to "K"
            else -> return count.toString()
        }
    val value = count.toDouble() / unit
    // Two digits at most, as ICU's short form does.
    val text = if (value >= 10) value.roundToLong().toString() else ((value * 10).roundToLong() / 10.0).toString().removeSuffix(".0")
    return text + suffix
}
