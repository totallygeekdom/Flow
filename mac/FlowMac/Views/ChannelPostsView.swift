import SwiftUI
import FlowCore

/// One community post, ready to show.
struct ChannelPost: Identifiable {
    let id: String
    let authorName: String
    let authorChannelId: String
    let avatarURL: URL?
    let text: String
    /// The pictures as YouTube's feed crops them, and the same whole.
    let imageURLs: [URL]
    let wholeImageURLs: [URL]
    let video: Video?
    let playlist: Playlist?
    let pollChoices: [PostPollChoice]
    let pollTotalText: String
    let likeText: String
    let commentText: String
    let publishedText: String
    let commentsParams: String
}

/// One choice of a post's poll. `ratio` is from 0 to 1, when YouTube says.
struct PostPollChoice {
    let text: String
    let imageURL: URL?
    let votesText: String
    let ratio: Double?
}

/// Opens a channel's community posts, pushed like a video or playlist.
struct ChannelPosts: Hashable {
    let channel: Channel
}

/// A channel's Posts: text, pictures, polls and shared videos, a page at a time, like the
/// Posts tab on Android.
struct ChannelPostsView: View {
    let channel: Channel

    var body: some View {
        ScrollView {
            ChannelPostsList(channel: channel)
        }
        .pageSelection()
        .pageTitle("\(channel.name) Posts")
    }
}

/// The posts themselves, for pages that scroll them along with something else.
struct ChannelPostsList: View {
    let channel: Channel

    @State private var posts: [ChannelPost] = []
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var nextPageFailed = false
    @State private var attempt = 0
    /// Two columns once there is room for them.
    @State private var isWide = false

    var body: some View {
        LazyVStack(spacing: 16) {
            PostColumns(posts: posts, isWide: isWide)
            footer
        }
        .padding()
        .frame(maxWidth: isWide ? 1280 : 760)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { isWide = $0 }
        .task(id: attempt) {
            guard posts.isEmpty else { return }
            errorMessage = nil
            isLoading = true
            do {
                let page = try await SharedEngine.channelPosts(channel)
                posts = page.posts
                continuation = page.continuation
            } catch {
                if Task.isCancelled { return }
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    @ViewBuilder private var footer: some View {
        if isLoading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if let errorMessage {
            LoadFailed(title: "Couldn't Load Posts", message: errorMessage) { attempt += 1 }
        } else if posts.isEmpty {
            ContentUnavailableView("No Posts", systemImage: "text.bubble", description: Text("\(channel.name) hasn't posted here."))
        } else if let token = continuation {
            if nextPageFailed {
                Button("Couldn't load more. Try Again") { nextPageFailed = false }
                    .capsuleButton()
                    .frame(maxWidth: .infinity).padding()
            } else {
                LoadMoreRow { await loadMore(token) }.id(token)
            }
        }
    }

    private func loadMore(_ token: String) async {
        do {
            let page = try await SharedEngine.channelPosts(channel, continuation: token)
            let known = Set(posts.map(\.id))
            posts += page.posts.filter { !known.contains($0.id) }
            continuation = page.posts.isEmpty ? nil : page.continuation
        } catch is CancellationError {
        } catch {
            print("Posts: next page failed: \(error)")
            nextPageFailed = true
        }
    }
}

/// Post cards in one column, or dealt left and right into two.
struct PostColumns: View {
    let posts: [ChannelPost]
    let isWide: Bool
    var opensAuthor = false

    var body: some View {
        if isWide {
            HStack(alignment: .top, spacing: 16) {
                column(posts.indices.filter { $0.isMultiple(of: 2) }.map { posts[$0] })
                column(posts.indices.filter { !$0.isMultiple(of: 2) }.map { posts[$0] })
            }
        } else {
            column(posts)
        }
    }

    private func column(_ posts: [ChannelPost]) -> some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(posts) { PostCard(post: $0, opensAuthor: opensAuthor) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

struct PostCard: View {
    let post: ChannelPost
    /// Set where the author isn't the page you're on.
    var opensAuthor = false
    /// A card in a sideways row: less text, one cropped picture, comments in a pop-up.
    var compact = false
    @State private var showsComments = false
    @State private var isExpanded = false
    @State private var shownHeight = 0.0
    @State private var fullHeight = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            author
            if !post.text.isEmpty { words }
            if !post.imageURLs.isEmpty {
                PostPictures(cropped: post.imageURLs, whole: post.wholeImageURLs, compact: compact,
                             name: PostImageSaver.baseName(channel: post.authorName, postId: post.id))
            }
            if !post.pollChoices.isEmpty {
                PostPoll(choices: post.pollChoices, totalText: post.pollTotalText)
            }
            if let video = post.video {
                VideoLink(video) { VideoCard(video: video) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 420)
            }
            if let playlist = post.playlist {
                SharedPlaylistRow(playlist: playlist)
            }
            actions
            if showsComments && !compact {
                Divider()
                PostComments(post: post, inPopover: false)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }

    private var author: some View {
        HStack(spacing: 10) {
            AsyncImage(url: post.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(.quaternary)
            }
            .frame(width: 40, height: 40)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                if opensAuthor && !post.authorChannelId.isEmpty {
                    NavigationLink(value: Channel(id: post.authorChannelId, name: post.authorName, thumbnailURL: post.avatarURL)) {
                        Text(post.authorName).font(.headline)
                    }
                    .buttonStyle(.plain)
                    .clickable()
                } else {
                    Text(post.authorName).font(.headline)
                }
                Text(post.publishedText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(linked)
                .lineLimit(isExpanded ? nil : compact ? 4 : 6)
                .selectableText()
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { shownHeight = $0 }
                // The same words unlimited, to tell whether any are cut off.
                .background(alignment: .top) {
                    Text(linked)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { fullHeight = $0 }
                        .hidden()
                }
            if !isExpanded && fullHeight > shownHeight + 1 {
                Button("Read more") { isExpanded = true }
                    .buttonStyle(.link)
                    .clickable()
            }
        }
    }

    /// The post's words with its web addresses made into links.
    private var linked: AttributedString {
        var result = AttributedString(post.text)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let all = NSRange(post.text.startIndex..., in: post.text)
        for match in detector?.matches(in: post.text, range: all) ?? [] {
            guard let url = match.url, let range = Range(match.range, in: post.text),
                  let found = Range<AttributedString.Index>(range, in: result) else { continue }
            result[found].link = url
        }
        return result
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Label(post.likeText.isEmpty ? "Like" : post.likeText, systemImage: "hand.thumbsup")
                .postAction()
            Spacer(minLength: 0)
            if let link = URL(string: "https://www.youtube.com/post/\(post.id)") {
                ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up").postAction() }
                    .buttonStyle(.plain)
                    .clickable()
                    .tooltip("Share")
            }
            Button { showsComments.toggle() } label: {
                Label(post.commentText.isEmpty ? "Comments" : post.commentText, systemImage: "bubble.left")
                    .postAction(isOn: showsComments)
            }
            .buttonStyle(.plain)
            .clickable()
            .tooltip("Comments")
            .popover(isPresented: Binding(get: { compact && showsComments }, set: { showsComments = $0 })) {
                ScrollView {
                    PostComments(post: post, inPopover: true).padding()
                }
                .frame(width: 420, height: 480)
            }
        }
    }
}

private extension View {
    /// A flat capsule: cards repeat down the page, so no glass.
    func postAction(isOn: Bool = false) -> some View {
        font(.callout)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(isOn ? AnyShapeStyle(Color.accentColor.opacity(0.25)) : AnyShapeStyle(.quaternary.opacity(0.6)),
                        in: Capsule())
            .contentShape(Capsule())
    }
}

/// A post's pictures: one whole, or several one at a time. Click for a larger view.
private struct PostPictures: View {
    let cropped: [URL]
    let whole: [URL]
    let compact: Bool
    /// Whose post it is and which, for a saved picture's name.
    let name: String

    @State private var index = 0
    @State private var isViewing = false

    var body: some View {
        Group {
            if compact {
                Color.clear
                    .aspectRatio(16.0 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: cropped[0]) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Rectangle().fill(.quaternary)
                        }
                    }
                    .clipped()
                    .overlay(alignment: .bottomTrailing) { count }
                    .thumbnailShape()
                    .viewsPicture { isViewing = true }
            } else if whole.count == 1 {
                AsyncImage(url: whole[0]) { image in
                    FitWithin(maxHeight: 520) { image.resizable() }
                        .thumbnailShape()
                        .viewsPicture { isViewing = true }
                } placeholder: {
                    RoundedRectangle(cornerRadius: 10).fill(.quaternary).frame(height: 260)
                }
                .frame(maxWidth: .infinity)
            } else {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .background(.quaternary.opacity(0.4))
                    .overlay { WholePicture(url: whole[index]) }
                    .thumbnailShape()
                    .viewsPicture { isViewing = true }
                    .overlay { PictureArrows(index: $index, total: whole.count) }
                    .overlay(alignment: .topTrailing) { count }
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $isViewing) { PictureViewer(urls: whole, index: index, name: name) }
    }

    @ViewBuilder private var count: some View {
        if cropped.count > 1 {
            Text("\(index + 1) / \(cropped.count)").thumbnailBadge()
        }
    }
}

private extension View {
    func viewsPicture(_ open: @escaping () -> Void) -> some View {
        Button(action: open) { contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .clickable()
            .hoverHelp("View picture")
            .accessibilityLabel("View picture")
    }
}

private struct WholePicture: View {
    let url: URL

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            ProgressView()
        }
        .id(url)
    }
}

/// Sizes a picture to the width offered, without letting it pass a height.
private struct FitWithin: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let own = subviews.first?.sizeThatFits(.unspecified), own.width > 0, own.height > 0 else { return .zero }
        var width = proposal.width ?? own.width
        if !width.isFinite { width = own.width }
        let scale = min(width / own.width, maxHeight / own.height)
        return CGSize(width: own.width * scale, height: own.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct PictureArrows: View {
    @Binding var index: Int
    let total: Int

    var body: some View {
        HStack {
            arrow("Previous picture", "chevron.left", by: -1)
            Spacer()
            arrow("Next picture", "chevron.right", by: 1)
        }
        .padding(8)
    }

    private func arrow(_ title: String, _ symbol: String, by step: Int) -> some View {
        let shows = (0..<total).contains(index + step)
        return Button { index += step } label: {
            Image(systemName: symbol)
                .fontWeight(.semibold)
                .frame(width: 30, height: 30)
                .background(.regularMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .clickable()
        .tooltip(title)
        .opacity(shows ? 1 : 0)
        .disabled(!shows)
    }
}

private struct PictureViewer: View {
    let urls: [URL]
    @State var index: Int
    let name: String
    @Environment(\.dismiss) private var dismiss
    /// What saving did, said under the picture.
    @State private var note: String?
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 12) {
            WholePicture(url: urls[index])
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { PictureArrows(index: $index, total: urls.count) }
            HStack {
                if urls.count > 1 {
                    Text("\(index + 1) / \(urls.count)").foregroundStyle(.secondary)
                }
                if let note {
                    Text(note).foregroundStyle(.secondary)
                }
                Spacer()
                if urls.count > 1 {
                    IconButton("Save all images", systemImage: "square.and.arrow.down.on.square") { save(Array(urls.indices)) }
                        .disabled(isSaving)
                        .clickable()
                }
                IconButton("Save image", systemImage: "square.and.arrow.down") { save([index]) }
                    .disabled(isSaving)
                    .clickable()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(width: 760, height: 620)
    }

    private func save(_ indices: [Int]) {
        isSaving = true
        Task {
            var saved = 0
            for i in indices where await PostImageSaver.save(urls[i], as: "\(name)-\(i + 1)") { saved += 1 }
            let failed = indices.count - saved
            note = failed > 0 ? "Couldn't save \(failed == 1 ? "1 image" : "\(failed) images")"
                : "Saved \(saved == 1 ? "1 image" : "\(saved) images") to Pictures/Flow/Posts"
            isSaving = false
        }
    }
}

/// A poll, as text bars or, when its choices have pictures, a grid of two.
private struct PostPoll: View {
    let choices: [PostPollChoice]
    let totalText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if choices.contains(where: { $0.imageURL != nil }) {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 10) {
                    ForEach(choices.indices, id: \.self) { picture(choices[$0]) }
                }
                .frame(maxWidth: 520)
            } else {
                ForEach(choices.indices, id: \.self) { bar(choices[$0]) }
            }
            if !totalText.isEmpty {
                Text(totalText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func bar(_ choice: PostPollChoice) -> some View {
        HStack {
            Text(choice.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if !choice.votesText.isEmpty {
                Text(choice.votesText).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(alignment: .leading) {
            if let ratio = choice.ratio {
                GeometryReader { space in
                    Rectangle().fill(Color.accentColor.opacity(0.25)).frame(width: space.size.width * ratio)
                }
            }
        }
        .background(.quaternary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 17))
    }

    private func picture(_ choice: PostPollChoice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    AsyncImage(url: choice.imageURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .clipped()
                .thumbnailShape()
            Text(choice.text).font(.callout)
            if let ratio = choice.ratio { ProgressView(value: min(max(ratio, 0), 1)) }
            if !choice.votesText.isEmpty {
                Text(choice.votesText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A playlist a post shares.
private struct SharedPlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        NavigationLink(value: playlist) {
            HStack(spacing: 12) {
                AsyncImage(url: playlist.thumbnailURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
                .frame(width: 128, height: 72)
                .clipped()
                .thumbnailShape()
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.title).fontWeight(.medium).lineLimit(2)
                    if let count = playlist.videoCount, count > 0 {
                        Text("\(count) videos").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// One entry of a post's own comment sort menu.
struct PostCommentSort {
    let title: String
    let token: String
}

/// The comments under a community post, a page at a time, in Android's Top, Newest or Oldest order.
private struct PostComments: View {
    let post: ChannelPost
    let inPopover: Bool

    private enum Order: Int, CaseIterable {
        case top, newest, oldest
    }

    @State private var comments: [Comment] = []
    @State private var nextToken: String?
    @State private var isLoading = true
    @State private var failed = false
    @State private var sorts: [PostCommentSort] = []
    @State private var order = Order.top
    /// Set when Oldest stopped before the oldest comment.
    @State private var isCapped = false

    @State private var isLoadingMore = false
    /// So that scrolling back to the card doesn't load them again.
    @State private var loadedOrder: Order?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Comments").font(.headline)
                Spacer()
                if sorts.count > 1 {
                    FilterMenu(title: "Sort comments", current: title(order), selection: $order) {
                        ForEach(Order.allCases, id: \.self) { Text(title($0)).tag($0) }
                    }
                }
            }
            if isCapped && order == .oldest {
                Text("Oldest of the latest \(comments.count) \(comments.count == 1 ? "comment" : "comments")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(comments) { CommentRow(comment: $0, isShort: false, isPost: true, inPopover: inPopover) }
                .environment(\.commentTarget, SavedCommentTarget(
                    id: post.id, kind: .post,
                    // A post has no title, so its first line stands in for one.
                    title: String((post.text.split(whereSeparator: \.isNewline).first ?? "").prefix(120)),
                    channelName: post.authorName, channelId: post.authorChannelId, thumbnailURL: post.avatarURL))
            if isLoading || isLoadingMore {
                ProgressView().frame(maxWidth: .infinity).padding(8)
            } else if failed {
                Text("Couldn't load comments.").foregroundStyle(.secondary)
            } else if let nextToken {
                // A button rather than loading on scroll, which would push the posts below away.
                Button("Show more comments") {
                    isLoadingMore = true
                    Task {
                        await more(nextToken)
                        isLoadingMore = false
                    }
                }
                .capsuleButton()
            } else if comments.isEmpty {
                Text("No comments").foregroundStyle(.secondary)
            }
        }
        // Loads again, from the start, for each order.
        .task(id: order) {
            guard loadedOrder != order else { return }
            await load(order)
        }
    }

    /// YouTube names Top and Newest; Oldest is Android's own.
    private func title(_ order: Order) -> String {
        switch order {
        case .top: sorts.first?.title.isEmpty == false ? sorts[0].title : "Top"
        case .newest: sorts.count > 1 && !sorts[1].title.isEmpty ? sorts[1].title : "Newest"
        case .oldest: "Oldest"
        }
    }

    private func load(_ order: Order) async {
        loadedOrder = nil
        comments = []
        nextToken = nil
        failed = false
        isCapped = false
        isLoading = true
        do {
            if sorts.isEmpty {
                let first = try await SharedEngine.postComments(post)
                sorts = first.sorts
                comments = first.page.comments
                nextToken = first.page.continuation
            } else if order == .oldest, sorts.count > 1 {
                let result = try await SharedEngine.oldestPostComments(newestToken: sorts[1].token)
                if Task.isCancelled { return }
                comments = result.comments
                isCapped = result.capped
            } else if sorts.indices.contains(order.rawValue) {
                let page = try await SharedEngine.postCommentsContinuation(sorts[order.rawValue].token)
                if Task.isCancelled { return }
                comments = page.comments
                nextToken = page.continuation
            }
        } catch {
            if Task.isCancelled { return }
            failed = true
        }
        isLoading = false
        if !failed { loadedOrder = order }
    }

    private func more(_ token: String) async {
        let asked = order
        do {
            let page = try await SharedEngine.postCommentsContinuation(token)
            guard asked == order else { return }
            var seen = Set(comments.map(\.id))
            comments += page.comments.filter { seen.insert($0.id).inserted }
            nextToken = page.comments.isEmpty ? nil : page.continuation
        } catch is CancellationError {
        } catch {
            guard asked == order else { return }
            nextToken = nil
            failed = true
        }
    }
}
