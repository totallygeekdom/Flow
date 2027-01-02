package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.utils.formatYouTubeRelativeTime
import io.github.aedev.flow.utils.relativedate.RelativeUploadDateParser

/** The age of a saved comment, as Android's SavedComment.kt keeps it growing. */
object FlowSavedComments {
    private val editedMark = Regex("""\s*\((?:edited)\)\s*$""", RegexOption.IGNORE_CASE)

    /** About when [published] ("2 years ago") was, in milliseconds; 0 when it can't be read. */
    fun publishedAt(published: String, nowMs: Long): Long =
        RelativeUploadDateParser.parse(published.replace(editedMark, ""), YouTube.locale.hl, nowMs) ?: 0L

    /** [published] moved on to today; as saved when [publishedAt] is 0. */
    fun age(publishedAt: Long, published: String): String =
        if (publishedAt <= 0L) {
            published
        } else {
            formatYouTubeRelativeTime(publishedAt) + editedMark.find(published)?.value.orEmpty()
        }
}
