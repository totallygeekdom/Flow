package io.github.aedev.flow.shared.compat

import io.github.aedev.flow.shared.time.platformTimeZoneId
import io.github.aedev.flow.shared.time.platformUtcOffsetSeconds

/** `java.util.Calendar.getInstance()` for reading the local date and time; only the instant can be set. */
// Swift would otherwise see this as a second `Calendar`.
@OptIn(kotlin.experimental.ExperimentalObjCName::class)
@kotlin.native.ObjCName("FlowCompatCalendar")
class Calendar private constructor(epochMillis: Long) {
    private val fields = IntArray(4)

    var timeInMillis: Long = epochMillis
        set(value) {
            field = value
            read(value)
        }

    init {
        read(epochMillis)
    }

    private fun read(epochMillis: Long) {
        val local = epochMillis + platformUtcOffsetSeconds(platformTimeZoneId(), epochMillis) * 1000L
        val days = local.floorDiv(86_400_000L)
        val millisOfDay = local - days * 86_400_000L
        // Howard Hinnant's civil_from_days.
        val z = days + 719_468
        val era = z.floorDiv(146_097)
        val doe = z - era * 146_097
        val yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val month = if (mp < 10) mp + 3 else mp - 9
        fields[YEAR] = (yoe + era * 400 + if (month <= 2) 1 else 0).toInt()
        fields[HOUR_OF_DAY] = (millisOfDay / 3_600_000L).toInt()
        // 1970-01-01 was a Thursday; Calendar counts Sunday as 1.
        fields[DAY_OF_WEEK] = ((days + 4).mod(7L) + 1).toInt()
        fields[MONTH] = (month - 1).toInt()
    }

    fun get(field: Int): Int = fields[field]

    companion object {
        const val YEAR = 0
        const val MONTH = 1
        const val HOUR_OF_DAY = 2
        const val DAY_OF_WEEK = 3
        const val SUNDAY = 1
        const val SATURDAY = 7

        fun getInstance(): Calendar = Calendar(System.currentTimeMillis())
    }
}
