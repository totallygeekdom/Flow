package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Comment
import io.github.aedev.flow.ui.components.shared.CommentMatcher
import io.github.aedev.flow.ui.components.shared.commentSearchTerms
import io.github.aedev.flow.ui.components.shared.foundRanges

/** A find in a text, in UTF-16 units: [start] up to but not including [end]. */
data class SharedTextRange(
    val start: Int,
    val end: Int,
)

/** Android's comment search over the comments already loaded, for the Mac app. */
object FlowCommentSearch {
    private val matcher = CommentMatcher()

    fun terms(query: String): List<String> = commentSearchTerms(query)

    fun matches(
        author: String,
        text: String,
        terms: List<String>,
    ): Boolean = matcher.matches(Comment("", author, "", text, 0, ""), terms)

    fun found(
        text: String,
        terms: List<String>,
    ): List<SharedTextRange> = foundRanges(text, terms).map { SharedTextRange(it.first, it.last + 1) }
}
