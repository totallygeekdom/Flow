import SwiftUI
import FlowCore

/// A video's comments, loaded a page at a time.
///
/// YouTube doesn't send comments with the video page; it sends a token, and
/// posting that token back returns the first page. Each page ends with the
/// token for the next one, which `LoadMoreRow` fetches as you scroll down.
@Observable @MainActor
final class CommentsStore {
    var comments: [Comment] = []
    var countText: String?

    /// Android's "Comments · 45".
    var title: String {
        guard let countText, !countText.isEmpty else { return "Comments" }
        return countText.localizedCaseInsensitiveContains("comment") ? countText : "Comments · \(countText)"
    }
    var nextToken: String?
    var failed = false
    var isShort = false
    private(set) var sorts: [CommentSort] = []
    /// Which of `sorts` is showing; YouTube starts on Top, its first.
    private(set) var sortIndex = 0
    private var loadedToken: String?
    /// Set when Oldest stopped before reaching the oldest comment.
    private(set) var cappedNote: String?
    var isTimed: Bool { sorts.count > 1 && sortIndex == sorts.count + 1 }
    /// Android's four orders: YouTube's Top and Newest, then Oldest and Timed, built from them.
    var sortTitles: [String] {
        let own = sorts.map(\.title)
        return sorts.count > 1 && !isShort ? own + ["Oldest", "Timed"] : own
    }

    /// Loads the first page, or keeps what's here when the token hasn't changed.
    func start(_ token: String?) async {
        guard loadedToken != token || token == nil else { return }
        comments = []
        countText = nil
        failed = false
        nextToken = nil
        loadedToken = nil
        sorts = []
        sortIndex = 0
        cappedNote = nil
        guard let token else { return }
        await load(token, first: true)
        if !Task.isCancelled && !failed { loadedToken = token }
    }

    /// Reads the comments again in another of the section's orders.
    func choose(_ index: Int) async {
        guard sortTitles.indices.contains(index), index != sortIndex else { return }
        sortIndex = index
        comments = []
        nextToken = nil
        failed = false
        cappedNote = nil
        if sorts.indices.contains(index) {
            await load(sorts[index].token, first: true)
            return
        }
        do {
            let top = sorts[0].token, newest = sorts[1].token
            if index == sorts.count {
                let read = try await SharedEngine.oldestComments(newestToken: newest)
                guard sortIndex == index else { return }
                comments = read.comments
                if read.capped { cappedNote = "Showing the oldest of the latest \(read.comments.count) comments" }
            } else {
                let found = try await SharedEngine.timedComments(newestToken: newest, topToken: top)
                guard sortIndex == index else { return }
                comments = found
            }
        } catch is CancellationError {
        } catch {
            if sortIndex == index { failed = true }
        }
    }

    func load(_ token: String, first: Bool) async {
        do {
            let page = isShort ? try await SharedEngine.shortComments(token) : try await SharedEngine.comments(token)
            var seen = Set(comments.map(\.id))
            comments += page.comments.filter { seen.insert($0.id).inserted }
            if first {
                countText = page.countText ?? countText
                if !page.sorts.isEmpty { sorts = page.sorts }
            }
            // An empty page means the end, even if YouTube sent another token.
            nextToken = page.comments.isEmpty ? nil : page.continuation
        } catch is CancellationError {
        } catch {
            failed = true
            nextToken = nil
        }
    }
}

/// The comments themselves, for a panel or a section.
struct CommentsList: View {
    let store: CommentsStore

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if let note = store.cappedNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.comments) { CommentRow(comment: $0, isShort: store.isShort) }
            if let nextToken = store.nextToken {
                LoadMoreRow { await store.load(nextToken, first: false) }
                    .id(nextToken)
            } else if store.failed {
                Text("Couldn't load comments.").foregroundStyle(.secondary)
            }
        }
    }
}

/// Comments as a section that folds away, used by the Shorts panel.
struct CommentsSection: View {
    let videoId: String
    let token: String?
    /// A Short's own comment panel loads through different requests than a watch page's.
    var isShort = false

    @State private var store = CommentsStore()
    @State private var isExpanded = true

    var body: some View {
        if let token {
            DisclosureGroup(isExpanded: $isExpanded) {
                CommentsList(store: store)
                    .padding(.top, 8)
            } label: {
                Text(store.title).font(.title3.bold())
            }
            .task(id: token) {
                store.isShort = isShort
                await store.start(token)
            }
            .padding(.top, 8)
        }
    }
}

struct CommentRow: View {
    let comment: Comment
    let isShort: Bool
    /// A community post's comments have replies of their own kind.
    var isPost = false

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showsReplies = false
    @State private var replies: [Comment] = []
    @State private var nextRepliesToken: String?
    @State private var repliesFailed = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: comment.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(.quaternary)
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                if let pinned = comment.pinnedText {
                    Label(pinned, systemImage: "pin.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    authorName
                    if let published = comment.publishedText {
                        Text(published).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)

                TranslatableText(text: comment.text)

                if let image = comment.imageURL, comment.imageWidth > 0, comment.imageHeight > 0 {
                    CommentImageView(url: image, ratio: Double(comment.imageWidth) / Double(comment.imageHeight))
                }

                HStack(spacing: 12) {
                    if let likes = comment.likeText {
                        Label(likes, systemImage: "hand.thumbsup")
                    }
                    if comment.replyCount > 0 {
                        let count = comment.replyCount == 1 ? "1 reply" : "\(comment.replyCount) replies"
                        if comment.repliesToken != nil {
                            Button {
                                withAnimation(.snappy) { showsReplies.toggle() }
                            } label: {
                                Label(count, systemImage: showsReplies ? "chevron.up" : "chevron.down")
                            }
                            .buttonStyle(.link)
                            .clickable()
                        } else {
                            Text(count)
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if showsReplies, let token = comment.repliesToken {
                    repliesList(firstToken: token)
                }
            }
        }
    }

    /// Replies sit under the comment, indented by the avatar column, and load a page at a time.
    private func repliesList(firstToken: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(replies) { CommentRow(comment: $0, isShort: isShort, isPost: isPost) }
            if repliesFailed {
                Button("Couldn't load replies. Try Again") { repliesFailed = false }
                    .buttonStyle(.link)
                    .clickable()
            } else if replies.isEmpty {
                LoadMoreRow { await loadReplies(firstToken) }
            } else if let next = nextRepliesToken {
                Button("Show More Replies") { Task { await loadReplies(next) } }
                    .buttonStyle(.link)
                    .clickable()
            }
        }
        .padding(.top, 6)
    }

    private func loadReplies(_ token: String) async {
        do {
            let page = isPost
                ? try await SharedEngine.postCommentsContinuation(token)
                : isShort
                    ? try await SharedEngine.shortCommentReplies(token)
                    : try await SharedEngine.commentReplies(token)
            var seen = Set(replies.map(\.id))
            replies += page.comments.filter { seen.insert($0.id).inserted }
            nextRepliesToken = page.comments.isEmpty ? nil : page.continuation
            if replies.isEmpty { repliesFailed = true }
        } catch is CancellationError {
        } catch {
            print("Comment \(comment.id): replies failed: \(error)")
            repliesFailed = true
        }
    }

    @ViewBuilder
    private var authorName: some View {
        let name = Text(comment.author).fontWeight(.semibold)
        if let channelId = comment.authorChannelId {
            let channel = Channel(id: channelId, name: comment.author.hasPrefix("@") ? String(comment.author.dropFirst()) : comment.author)
            if isPost {
                // Post comments are in a sheet, which has nowhere to push a page: close it first.
                Button {
                    dismiss()
                    appState.path.append(channel)
                } label: { name }
                .buttonStyle(.plain)
                .clickable()
            } else {
                NavigationLink(value: channel) { name }
                    .buttonStyle(.plain)
                    .clickable()
            }
        } else {
            name
        }
    }
}
