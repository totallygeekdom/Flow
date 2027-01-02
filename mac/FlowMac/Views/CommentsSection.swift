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
    var hasLoaded: Bool { loadedToken != nil }
    /// True while the first page of an order is on its way.
    private(set) var isLoading = false
    /// Reads the Timed list, while that's the order.
    private var timed: TimedCommentsReader?
    private(set) var timedHasMore = false
    private(set) var isLoadingMore = false
    /// Android reads eight pages of each order, then two more per "Load more comments".
    private static let timedSteps = 8, moreTimedSteps = 2
    /// Set when Oldest stopped before reaching the oldest comment.
    private(set) var cappedNote: String?
    var isTimed: Bool { sorts.count > 1 && sortIndex == sorts.count + 1 }

    /// Android's Saved chip: the comments you kept here instead of YouTube's.
    var showsSaved = false

    // Android's search through the comments loaded so far; YouTube has no comment search.
    var isSearchOpen = false
    var query = ""
    private(set) var terms: [String] = []
    /// True while "Keep searching" reads more pages.
    private(set) var isSearchReading = false
    private var searchReading: Task<Void, Never>?
    /// Replies that have been read, which the search looks through too.
    var loadedReplies: [String: [Comment]] = [:]
    /// What one press of "Keep searching" reads at most, and the new matches that end it early.
    private static let pagesPerPress = 25, matchesPerPress = 20

    var isSearching: Bool { !terms.isEmpty }

    func matches(_ comment: Comment) -> Bool {
        SharedEngine.commentMatches(author: comment.author, text: comment.text, terms: terms)
    }

    func foundInReplies(_ comment: Comment) -> Bool {
        isSearching && !matches(comment) && loadedReplies[comment.id]?.contains(where: matches) == true
    }

    func filtered(_ list: [Comment]) -> [Comment] {
        isSearching ? list.filter { matches($0) || foundInReplies($0) } : list
    }

    func applySearch(_ query: String) {
        stopSearchReading()
        terms = SharedEngine.commentSearchTerms(query)
    }

    func closeSearch() {
        isSearchOpen = false
        query = ""
        applySearch("")
    }

    func searchMore() {
        guard !isSearchReading else { return }
        isSearchReading = true
        searchReading = Task {
            let enough = filtered(comments).count + Self.matchesPerPress
            var pages = 0
            while pages < Self.pagesPerPress, let token = nextToken, !Task.isCancelled {
                let before = comments.count
                await load(token, first: false)
                pages += 1
                if comments.count == before || filtered(comments).count >= enough { break }
            }
            if !Task.isCancelled { isSearchReading = false }
        }
    }

    private func stopSearchReading() {
        searchReading?.cancel()
        searchReading = nil
        isSearchReading = false
    }
    /// Android's four orders: YouTube's Top and Newest, then Oldest and Timed, built from them.
    var sortTitles: [String] {
        let own = sorts.map(\.title)
        return sorts.count > 1 ? own + ["Oldest", "Timed"] : own
    }

    /// Loads the first page, or keeps what's here when the token hasn't changed.
    func start(_ token: String?) async {
        guard loadedToken != token || token == nil else { return }
        let hadComments = loadedToken != nil
        comments = []
        countText = nil
        failed = false
        nextToken = nil
        loadedToken = nil
        sorts = []
        sortIndex = 0
        cappedNote = nil
        // Another video starts on its own order.
        if hadComments { showsSaved = false }
        loadedReplies = [:]
        closeSearch()
        dropTimed()
        guard let token else { return }
        await load(token, first: true)
        if !Task.isCancelled && !failed { loadedToken = token }
    }

    /// Reads the comments again in another of the section's orders.
    func choose(_ index: Int) async {
        showsSaved = false
        guard sortTitles.indices.contains(index), index != sortIndex else { return }
        stopSearchReading()
        sortIndex = index
        comments = []
        nextToken = nil
        failed = false
        cappedNote = nil
        dropTimed()
        if sorts.indices.contains(index) {
            await load(sorts[index].token, first: true)
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let top = sorts[0].token, newest = sorts[1].token
            if index == sorts.count {
                let read = try await SharedEngine.oldestComments(newestToken: newest, reel: isShort)
                guard sortIndex == index else { return }
                comments = read.comments
                if read.capped { cappedNote = "Showing the oldest of the latest \(read.comments.count) comments" }
            } else {
                let reader = TimedCommentsReader(newestToken: newest, topToken: top, reel: isShort)
                timed = reader
                try await walk(reader, steps: Self.timedSteps)
            }
        } catch is CancellationError {
        } catch {
            if sortIndex == index { failed = true }
        }
    }

    func loadMoreTimed() async {
        guard let timed, !isLoadingMore else { return }
        // A failure keeps what's here, and the button to try again.
        try? await walk(timed, steps: Self.moreTimedSteps)
    }

    private func dropTimed() {
        timed = nil
        timedHasMore = false
        isLoadingMore = false
    }

    /// Shows each step as it comes. Another order or video drops the reader, which ends this.
    private func walk(_ reader: TimedCommentsReader, steps: Int) async throws {
        isLoadingMore = true
        defer { if timed === reader { isLoadingMore = false } }
        for _ in 0..<steps {
            let found = try await reader.step()
            guard timed === reader, !Task.isCancelled else { return }
            comments = found
            isLoading = false
            timedHasMore = reader.hasMore
            if !reader.hasMore { break }
        }
    }

    func load(_ token: String, first: Bool) async {
        if first { isLoading = true }
        defer { if first { isLoading = false } }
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

/// The search box over the comments, with how many of the loaded ones match.
private struct CommentSearchField: View {
    @Bindable var store: CommentsStore
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Search comments", text: $store.query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onExitCommand { store.closeSearch() }
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { focused = true }
        .task(id: store.query) {
            if !store.query.trimmingCharacters(in: .whitespaces).isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if !Task.isCancelled { store.applySearch(store.query) }
        }
    }

    private var note: String {
        guard store.isSearching else { return "Searches the comments loaded so far" }
        let found = store.filtered(store.comments).count
        return "\(found) match\(found == 1 ? "" : "es") in \(store.comments.count) loaded comments"
    }
}

/// The comments themselves, for the video page or the Shorts panel.
struct CommentsList: View {
    let store: CommentsStore
    /// On the video page, where the Timed list can follow the video.
    var canFollow = false

    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @Environment(\.commentTarget) private var target
    /// Saved comments listed since Saved was chosen: one you unsave stays until you leave, so a
    /// mistaken click can be taken back.
    @State private var kept: [SavedComment] = []
    /// Android's "Follow the video", on by default.
    @AppStorage("timedCommentsFollow") private var follow = true
    /// The latest comment the video has reached, or nil before the first.
    @State private var reached: Int?

    private var following: Bool { canFollow && follow && store.isTimed && !store.isSearching }

    /// The Timed list, latest first. YouTube also marks times past the end, which go.
    private var timedList: [Comment] {
        let duration = canFollow ? controller.duration : 0
        return store.comments.filter { duration <= 0 || Double($0.timedSeconds ?? 0) <= duration }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if let note = store.cappedNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if store.isSearchOpen {
                CommentSearchField(store: store)
            }
            if store.showsSaved {
                savedRows
            } else if store.isSearching {
                searchRows
            } else if store.isTimed {
                timedRows
            } else {
                ForEach(store.comments) { row($0) }
                if let nextToken = store.nextToken {
                    LoadMoreRow { await store.load(nextToken, first: false) }
                        .id(nextToken)
                } else if store.failed {
                    Text("Couldn't load comments.").foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: appState.savedCommentsRequest, initial: true) {
            guard let target, appState.savedCommentsRequest == target.id else { return }
            appState.savedCommentsRequest = nil
            store.showsSaved = true
        }
        .onChange(of: store.showsSaved ? savedHere : [], initial: true) { _, saved in
            if !store.showsSaved { kept = [] }
            let known = Set(kept.map(\.id))
            kept += saved.filter { !known.contains($0.id) }
        }
    }

    private var savedHere: [SavedComment] {
        guard let target else { return [] }
        return library.data.savedComments.filter { $0.targetId == target.id }
    }

    /// As YouTube just sent them where they're loaded, which brings their links and replies.
    @ViewBuilder
    private var savedRows: some View {
        let loaded = Dictionary((store.comments + store.loadedReplies.values.flatMap { $0 }).map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
        let shown = store.filtered(kept.map { loaded[$0.id] ?? $0.row })
        if shown.isEmpty {
            Text(store.isSearching ? "No saved comments match" : "No saved comments").foregroundStyle(.secondary)
        }
        ForEach(shown) { row($0) }
    }

    private func row(_ comment: Comment) -> CommentRow {
        CommentRow(comment: comment, isShort: store.isShort, finds: store.terms,
                   opensReplies: store.foundInReplies(comment),
                   knownReplies: store.loadedReplies[comment.id] ?? []) { store.loadedReplies[comment.id] = $0 }
    }

    /// The matches, then a button that reads more pages, their progress, or that none are left.
    @ViewBuilder
    private var searchRows: some View {
        let list = store.isTimed ? timedList.reversed() : store.comments
        let found = store.filtered(list)
        if found.isEmpty {
            Text("No loaded comments match").foregroundStyle(.secondary)
        }
        ForEach(found) { row($0) }
        // Oldest and Timed say for themselves how far they read.
        if store.sortIndex < max(store.sorts.count, 1) {
            if store.isSearchReading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if store.nextToken != nil {
                Button("Keep searching") { store.searchMore() }
                    .buttonStyle(.link)
                    .clickable()
            } else {
                Text("Every comment was searched")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// While following, only what the video has reached; otherwise all of it in playing order.
    @ViewBuilder
    private var timedRows: some View {
        let list = timedList
        let shown = following ? Array(reached.map { list.dropFirst($0) } ?? []) : list.reversed()
        if canFollow {
            Toggle("Follow the video", isOn: $follow)
                .toggleStyle(.switch)
                .controlSize(.small)
                .background {
                    if following { TimedAnchorClock(seconds: list.map { $0.timedSeconds ?? 0 }, reached: $reached) }
                }
        }
        if store.isLoading || (list.isEmpty && store.isLoadingMore) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        } else if list.isEmpty {
            Text(store.failed ? "Couldn't load comments." : "No comments with a timestamp yet")
                .foregroundStyle(.secondary)
        }
        ForEach(shown) { comment in
            row(comment)
                .padding(6)
                .background(.quaternary.opacity(following && comment.id == shown.first?.id ? 1 : 0),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(-6)
        }
        if following, !list.isEmpty {
            nextRow(list)
        }
        if !store.isLoading {
            if store.isLoadingMore, !list.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if store.timedHasMore, !store.isLoadingMore {
                Button("Load more comments") { Task { await store.loadMoreTimed() } }
                    .buttonStyle(.link)
                    .clickable()
            }
        }
    }

    /// When the next comment comes, as a time to jump to.
    @ViewBuilder
    private func nextRow(_ list: [Comment]) -> some View {
        let next: Int? = if let reached {
            reached > 0 && reached <= list.count ? list[reached - 1].timedSeconds : nil
        } else {
            list.last?.timedSeconds
        }
        Group {
            if let next {
                let time = Duration.seconds(next)
                    .formatted(.time(pattern: next >= 3600 ? .hourMinuteSecond : .minuteSecond))
                Button {
                    controller.seek(to: Double(next))
                } label: {
                    Text(reached == nil
                        ? "Comments about what you're watching show up here as the video plays. The next one is at \(time)."
                        : "Next comment at \(time)")
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .hoverHelp("Jump to \(time)")
                .clickable()
            } else {
                Text("No more timed comments in this video")
                    .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.secondary)
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Watches the time in a view of its own, and passes on only a change of comment.
private struct TimedAnchorClock: View {
    /// Latest first.
    let seconds: [Int]
    @Binding var reached: Int?
    @Environment(PlayerController.self) private var controller

    var body: some View {
        let index = seconds.firstIndex { $0 <= Int(controller.currentTime) }
        Color.clear
            .onChange(of: [index ?? -1, seconds.count], initial: true) { reached = index }
    }
}

struct CommentRow: View {
    let comment: Comment
    let isShort: Bool
    /// A community post's comments have replies of their own kind.
    var isPost = false
    /// A pop-up has nowhere to push a page: it closes first.
    var inPopover = false
    var finds: [String] = []
    /// A search found one of the replies, so they show.
    var opensReplies = false
    /// Replies read earlier, which a row that scrolled away gets back.
    var knownReplies: [Comment] = []
    var onReplies: ([Comment]) -> Void = { _ in }

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.commentTarget) private var target
    @Environment(\.dismiss) private var dismiss
    @State private var showsReplies = false
    @State private var replies: [Comment] = []
    /// Deeper replies you opened.
    @State private var unfolded: Set<String> = []
    @State private var nextRepliesToken: String?
    @State private var repliesFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ownComment
                .fixedSize(horizontal: false, vertical: true)
            if threadOpen, let token = comment.repliesToken {
                repliesList(firstToken: token)
                    .padding(.leading, ThreadLines.step)
            }
        }
    }

    private var threadOpen: Bool { (showsReplies || opensReplies) && comment.repliesToken != nil }

    private var ownComment: some View {
        HStack(alignment: .top, spacing: ThreadLines.step - ThreadLines.picture) {
            VStack(spacing: 0) {
                CommentAvatar(url: comment.avatarURL)
                // The line down to the replies.
                if threadOpen {
                    Rectangle().fill(.separator).frame(width: 1).frame(maxHeight: .infinity)
                }
            }
            .frame(width: ThreadLines.picture)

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

                TranslatableText(text: comment.text, emojis: comment.emojis, onlyIfForeign: true, finds: finds)

                if let image = comment.imageURL, comment.imageWidth > 0, comment.imageHeight > 0 {
                    CommentImageView(url: image, ratio: Double(comment.imageWidth) / Double(comment.imageHeight))
                }

                HStack(spacing: 12) {
                    if let target {
                        saveThumb(on: target)
                    } else if let likes = comment.likeText {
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The thumb keeps the comment on this Mac; YouTube is never told.
    private func saveThumb(on target: SavedCommentTarget) -> some View {
        let saved = library.data.hasSavedComment(comment.id)
        let help = saved ? "Remove saved comment" : "Save comment"
        return Button {
            library.toggleSavedComment(comment, on: target)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: saved ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .symbolSwap(saved ? "hand.thumbsup.fill" : "hand.thumbsup")
                if let likes = comment.likeText { Text(likes) }
            }
            .foregroundStyle(saved ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(help)
        .hoverHelp(help)
        .clickable()
    }

    /// Android's threads: each reply hangs off the line from the picture it answered. YouTube
    /// sends one flat list, so the shared engine reads who answered whom from the leading @handle.
    private func repliesList(firstToken: String) -> some View {
        let byId = Dictionary(replies.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A search shows every reply, so nothing it found is folded away.
        let rows = SharedEngine.threadRows(replies, hasMore: nextRepliesToken != nil,
                                           unfolded: finds.isEmpty ? unfolded : Set(replies.map(\.id)))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.key) { item in
                switch item.kind {
                case .reply:
                    if let reply = byId[item.id] {
                        CommentRow(comment: reply, isShort: isShort, isPost: isPost, inPopover: inPopover, finds: finds)
                            .padding(.leading, CGFloat(item.lines.column - 1) * ThreadLines.step)
                            .padding(.top, ThreadLines.spacing)
                            .background(alignment: .topLeading) { threadLines(item.lines) }
                    }
                case .folded:
                    threadLabel(item.count == 1 ? "1 reply" : "\(item.count) replies", lines: item.lines) {
                        unfolded.insert(item.id)
                    }
                case .more:
                    threadLabel("Load more replies", lines: item.lines) {
                        if let next = nextRepliesToken { Task { await loadReplies(next) } }
                    }
                }
            }
            if repliesFailed {
                Button("Couldn't load replies. Try Again") { repliesFailed = false }
                    .buttonStyle(.link)
                    .clickable()
                    .padding(.top, ThreadLines.spacing)
            } else if replies.isEmpty {
                LoadMoreRow { await loadReplies(firstToken) }
            }
        }
        .onAppear { if replies.isEmpty { replies = knownReplies } }
    }

    private func threadLines(_ lines: ThreadLines, atCentre: Bool = false) -> some View {
        ThreadLineShape(lines: lines, atCentre: atCentre).stroke(.separator, lineWidth: 1)
    }

    private func threadLabel(_ title: String, lines: ThreadLines, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.link)
            .clickable()
            .padding(.leading, CGFloat(lines.column - 1) * ThreadLines.step)
            .padding(.top, ThreadLines.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) { threadLines(lines, atCentre: true) }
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
            onReplies(replies)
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
            if inPopover {
                Button {
                    dismiss()
                    appState.path.append(channel)
                } label: { name }
                .buttonStyle(.plain)
                .clickable()
            } else {
                PageLink(channel) { name }
                    .buttonStyle(.plain)
                    .clickable()
            }
        } else {
            name
        }
    }
}
