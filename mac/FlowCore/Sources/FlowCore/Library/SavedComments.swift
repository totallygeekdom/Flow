import Foundation

/// A comment kept on this Mac with its thumb. YouTube is never told.
/// The fields and their names are Android's `SavedCommentEntity`, so backups carry them as they are.
public struct SavedComment: Codable, Identifiable, Hashable, Sendable {
    /// What it was written under: `targetKind` is one of these names.
    public enum Kind: String, Sendable { case video = "Video", short = "Short", post = "Post" }

    public var id: String
    public var text: String
    public var authorName: String
    public var authorChannelId: String
    public var authorAvatarUrl: String
    public var likeCountText: String
    /// YouTube's own words for the age when it was saved, such as "2 years ago (edited)".
    public var publishedText: String
    /// About when that was, in milliseconds; nil when the words couldn't be read.
    public var publishedAt: Int64?
    public var imageUrl: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var targetId: String
    public var targetKind: String
    public var targetTitle: String
    public var targetChannelName: String
    public var targetChannelId: String
    public var targetThumbnailUrl: String
    public var targetDurationSeconds: Int
    public var savedAt: Int64

    public var kind: Kind { Kind(rawValue: targetKind) ?? .video }
}

/// What a comment being saved was written under.
public struct SavedCommentTarget: Hashable, Sendable {
    public var id: String
    public var kind: SavedComment.Kind
    public var title: String
    public var channelName: String
    public var channelId: String
    public var thumbnailURL: URL?
    public var duration: TimeInterval

    public init(id: String, kind: SavedComment.Kind, title: String = "", channelName: String = "",
                channelId: String = "", thumbnailURL: URL? = nil, duration: TimeInterval = 0) {
        self.id = id
        self.kind = kind
        self.title = title
        self.channelName = channelName
        self.channelId = channelId
        self.thumbnailURL = thumbnailURL
        self.duration = duration
    }
}

extension SavedComment {
    public init(_ comment: Comment, on target: SavedCommentTarget, publishedAt: Int64?, savedAt: Int64) {
        let pictured = comment.imageURL != nil
        self.init(id: comment.id, text: comment.text, authorName: comment.author,
                  authorChannelId: comment.authorChannelId ?? "",
                  authorAvatarUrl: comment.avatarURL?.absoluteString ?? "",
                  likeCountText: comment.likeText ?? "", publishedText: comment.publishedText ?? "",
                  publishedAt: publishedAt, imageUrl: comment.imageURL?.absoluteString,
                  imageWidth: pictured ? comment.imageWidth : nil, imageHeight: pictured ? comment.imageHeight : nil,
                  targetId: target.id, targetKind: target.kind.rawValue, targetTitle: target.title,
                  targetChannelName: target.channelName, targetChannelId: target.channelId,
                  targetThumbnailUrl: target.thumbnailURL?.absoluteString ?? "",
                  targetDurationSeconds: Int(target.duration), savedAt: savedAt)
    }

    /// The comment as a row of its own: no replies to open. `age` is how old it is now.
    public func comment(age: String) -> Comment {
        var comment = Comment(id: id, author: authorName,
                              authorChannelId: authorChannelId.isEmpty ? nil : authorChannelId,
                              avatarURL: URL(string: authorAvatarUrl), text: text,
                              publishedText: age.isEmpty ? nil : age,
                              likeText: likeCountText.isEmpty ? nil : likeCountText)
        comment.imageURL = imageUrl.flatMap(URL.init(string:))
        comment.imageWidth = imageWidth ?? 0
        comment.imageHeight = imageHeight ?? 0
        return comment
    }
}

extension Array where Element == SavedComment {
    /// Android's search: the words, author, title or channel hold every word of `query`.
    public func matching(_ query: String) -> [SavedComment] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return self }
        return filter { comment in
            let fields = [comment.text, comment.authorName, comment.targetTitle, comment.targetChannelName]
            return words.allSatisfy { word in fields.contains { $0.localizedCaseInsensitiveContains(word) } }
        }
    }
}

extension LibraryData {
    public func hasSavedComment(_ id: String) -> Bool { savedComments.contains { $0.id == id } }

    /// Puts a comment back, or adds it, keeping newest save first.
    public mutating func restoreSavedComments(_ comments: [SavedComment]) {
        let ids = Set(comments.map(\.id))
        savedComments.removeAll { ids.contains($0.id) }
        savedComments = (savedComments + comments).sorted { $0.savedAt > $1.savedAt }
    }

    public mutating func removeSavedComment(_ id: String) {
        savedComments.removeAll { $0.id == id }
    }
}
