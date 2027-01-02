package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Comment
import io.github.aedev.flow.ui.components.shared.CommentThreadRow
import io.github.aedev.flow.ui.components.shared.buildCommentReplyTree
import io.github.aedev.flow.ui.components.shared.commentThreadRows
import io.github.aedev.flow.utils.ThumbnailUrlResolver

/** One reply, as far as laying out the thread needs it. */
class SharedReply(
    val id: String,
    val author: String,
    val text: String,
)

/**
 * One row under a comment: a reply, "N replies" folded away, or "Load more replies".
 * [id] is the reply's, or the folded replies' parent's. The rest say where Android draws the lines.
 */
class SharedThreadRow(
    val kind: String,
    val id: String,
    val count: Int,
    val column: Int,
    val elbowFrom: Int,
    val through: List<Int>,
    /** The column of the line that drops from this row's avatar, or -1. */
    val ownLine: Int,
)

/** Android's reply threads: who answered whom, read from the leading @handle. */
object FlowCommentThreads {
    fun rows(
        replies: List<SharedReply>,
        hasMore: Boolean,
        unfolded: List<String>,
    ): List<SharedThreadRow> {
        val tree =
            buildCommentReplyTree(
                replies.map {
                    Comment(id = it.id, author = it.author, authorThumbnail = "", text = it.text, likeCount = 0, publishedTime = "")
                },
            )
        val open = unfolded.toHashSet()
        return commentThreadRows(tree, hasMore) { it in open }.map { row ->
            val (kind, id, count) =
                when (row) {
                    is CommentThreadRow.Reply -> Triple("reply", row.comment.id, 0)
                    is CommentThreadRow.Folded -> Triple("folded", row.parentId, row.count)
                    is CommentThreadRow.MoreReplies -> Triple("more", "", 0)
                }
            val lines = row.lines
            SharedThreadRow(kind, id, count, lines.column, lines.elbowFrom, lines.through.toList(), lines.ownLine ?: -1)
        }
    }

    /** A post picture at the size it was uploaded, for saving. */
    fun originalPostImage(url: String): String = ThumbnailUrlResolver.originalPostImage(url)
}
