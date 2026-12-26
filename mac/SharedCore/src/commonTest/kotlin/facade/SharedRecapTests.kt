package facade

import io.github.aedev.flow.data.stats.LedgerTime
import io.github.aedev.flow.shared.compat.LocalDate
import io.github.aedev.flow.shared.compat.YearMonth
import kotlin.test.Test
import kotlin.test.assertEquals

class SharedRecapTests {
    @Test
    fun calendarStandInsCountLikeJava() {
        assertEquals("THURSDAY", LocalDate.of(2026, 12, 24).dayOfWeek.name)
        assertEquals("2027-01-01", LocalDate.of(2026, 12, 31).plusDays(1).toString())
        assertEquals(29, YearMonth.of(2028, 2).lengthOfMonth())
        assertEquals("2025-12", YearMonth.of(2026, 1).minusMonths(1).toString())
        assertEquals("2026-09", LedgerTime.monthKey(YearMonth.parse("2026-09")))
    }
}
