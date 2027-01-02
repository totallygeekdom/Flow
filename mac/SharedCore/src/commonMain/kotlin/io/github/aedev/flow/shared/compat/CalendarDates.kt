// The little of java.time's calendar types the recap ledger uses.
package io.github.aedev.flow.shared.compat

import io.github.aedev.flow.shared.time.Instant
import io.github.aedev.flow.shared.time.ZoneId

enum class DayOfWeek {
    MONDAY, TUESDAY, WEDNESDAY, THURSDAY, FRIDAY, SATURDAY, SUNDAY;

    val value: Int get() = ordinal + 1
}

/** A day, counted from 1970-01-01. */
class LocalDate private constructor(private val epochDay: Long) : Comparable<LocalDate> {
    private val parts = civil(epochDay)
    val year: Int get() = parts.first
    val monthValue: Int get() = parts.second
    val dayOfMonth: Int get() = parts.third

    /** 1970-01-01 was a Thursday. */
    val dayOfWeek: DayOfWeek get() = DayOfWeek.entries[(epochDay + 3).mod(7L).toInt()]

    fun toEpochDay(): Long = epochDay

    fun plusDays(days: Long) = LocalDate(epochDay + days)

    fun minusDays(days: Long) = LocalDate(epochDay - days)

    override fun compareTo(other: LocalDate) = epochDay.compareTo(other.epochDay)

    override fun equals(other: Any?) = other is LocalDate && other.epochDay == epochDay

    override fun hashCode() = epochDay.hashCode()

    override fun toString() = "$year-${two(monthValue)}-${two(dayOfMonth)}"

    companion object {
        fun ofEpochDay(day: Long) = LocalDate(day)

        /** Far outside any date Flow records; java.time's own limits overflow epoch days here. */
        val MIN = LocalDate(-100_000_000L)
        val MAX = LocalDate(100_000_000L)

        /** "2026-12-23"; throws for anything else, such as a day that month doesn't have. */
        fun parse(text: CharSequence): LocalDate {
            val match = requireNotNull(Regex("""(\d{4})-(\d{2})-(\d{2})""").matchEntire(text)) { "not a date: $text" }
            val (year, month, day) = match.destructured
            val date = of(year.toInt(), month.toInt(), day.toInt())
            require(date.toString() == text.toString()) { "not a date: $text" }
            return date
        }

        fun of(year: Int, month: Int, day: Int): LocalDate {
            // Howard Hinnant's days_from_civil.
            val y = (if (month <= 2) year - 1 else year).toLong()
            val era = y.floorDiv(400L)
            val yearOfEra = y - era * 400
            val dayOfYear = (153 * (if (month > 2) month - 3 else month + 9) + 2) / 5 + day - 1
            val dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
            return LocalDate(era * 146097 + dayOfEra - 719468)
        }

        fun now(): LocalDate = ZonedDateTime.ofInstant(Instant.now(), ZoneId.systemDefault()).toLocalDate()

        private fun civil(epochDay: Long): Triple<Int, Int, Int> {
            val z = epochDay + 719468
            val era = z.floorDiv(146097L)
            val dayOfEra = z - era * 146097
            val yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365
            val dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
            val mp = (5 * dayOfYear + 2) / 153
            val day = (dayOfYear - (153 * mp + 2) / 5 + 1).toInt()
            val month = (if (mp < 10) mp + 3 else mp - 9).toInt()
            val year = (yearOfEra + era * 400 + if (month <= 2) 1 else 0).toInt()
            return Triple(year, month, day)
        }
    }
}

class YearMonth private constructor(val year: Int, val monthValue: Int) : Comparable<YearMonth> {
    fun atDay(day: Int): LocalDate = LocalDate.of(year, monthValue, day)

    fun isValidDay(day: Int): Boolean = day >= 1 && day <= lengthOfMonth()

    fun lengthOfMonth(): Int =
        (plusMonths(1).atDay(1).toEpochDay() - atDay(1).toEpochDay()).toInt()

    fun plusMonths(months: Long): YearMonth {
        val total = year * 12L + (monthValue - 1) + months
        return YearMonth(total.floorDiv(12L).toInt(), total.mod(12L).toInt() + 1)
    }

    fun minusMonths(months: Long): YearMonth = plusMonths(-months)

    fun isBefore(other: YearMonth) = this < other

    override fun compareTo(other: YearMonth) = compareValuesBy(this, other, { it.year }, { it.monthValue })

    override fun equals(other: Any?) = other is YearMonth && other.year == year && other.monthValue == monthValue

    override fun hashCode() = year * 12 + monthValue

    override fun toString() = "$year-${two(monthValue)}"

    companion object {
        fun of(year: Int, month: Int) = YearMonth(year, month)

        fun from(date: LocalDate) = YearMonth(date.year, date.monthValue)

        fun from(time: ZonedDateTime) = from(time.toLocalDate())

        fun now() = from(LocalDate.now())

        fun parse(text: String): YearMonth {
            val match = requireNotNull(Regex("""(\d{4})-(\d{2})""").matchEntire(text)) { "Not a month: $text" }
            val (year, month) = match.destructured
            require(month.toInt() in 1..12) { "Not a month: $text" }
            return YearMonth(year.toInt(), month.toInt())
        }
    }
}

class ZonedDateTime private constructor(private val localSeconds: Long) {
    fun toLocalDate(): LocalDate = LocalDate.ofEpochDay(localSeconds.floorDiv(86_400L))

    val dayOfMonth: Int get() = toLocalDate().dayOfMonth
    val hour: Int get() = (localSeconds.mod(86_400L) / 3600).toInt()

    companion object {
        fun ofInstant(instant: Instant, zone: ZoneId): ZonedDateTime =
            ZonedDateTime(instant.epochMillis.floorDiv(1000L) + zone.rules.getOffset(instant).totalSeconds)
    }
}

private fun two(value: Int) = value.toString().padStart(2, '0')
