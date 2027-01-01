import FlowCore
import FlowShared
import Foundation

/// Saved comments, with their ages read by the shared engine.
extension SavedComment {
    static func saving(_ comment: FlowCore.Comment, on target: SavedCommentTarget) -> SavedComment {
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        let published = FlowSavedComments.shared.publishedAt(published: comment.publishedText ?? "", nowMs: now)
        return SavedComment(comment, on: target, publishedAt: published > 0 ? published : nil, savedAt: now)
    }

    /// The comment as a row of its own, with an age that has moved on since it was saved.
    var row: FlowCore.Comment {
        comment(age: FlowSavedComments.shared.age(publishedAt: publishedAt ?? 0, published: publishedText))
    }
}
