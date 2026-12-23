package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.shared.compat.System
import io.github.aedev.flow.utils.relativedate.RelativeUploadDateParser

/**
 * The rule behind Android's "Exact date" (utils/DateDisplay's exactUploadTimestamp): a calendar date
 * only when something knows it. "1 year ago" alone covers twelve months, so it gets none.
 */
object FlowDates {
    /** The upload's moment in milliseconds, or 0 when only a rough age is known. */
    fun exactMillis(publishedText: String?, publishedAtMillis: Long): Long {
        if (publishedText.isNullOrBlank()) return publishedAtMillis
        val now = System.currentTimeMillis()
        val hl = YouTube.locale.hl
        val age = RelativeUploadDateParser.read(publishedText, hl, now) ?: return publishedAtMillis
        if (!age.placesCalendarDay) return 0L
        if (publishedAtMillis > 0L) return publishedAtMillis
        return RelativeUploadDateParser.parse(publishedText, hl, now) ?: 0L
    }
}
