import SwiftUI
import FlowCore

/// One community post, ready to show.
struct ChannelPost: Identifiable {
    let id: String
    let authorName: String
    let authorChannelId: String
    let avatarURL: URL?
    let text: String
    let imageURLs: [URL]
    let video: Video?
    let pollChoices: [String]
    let likeText: String
    let commentText: String
    let publishedText: String
    let commentsParams: String
}

/// Opens a channel's community posts, pushed like a video or playlist.
struct ChannelPosts: Hashable {
    let channel: Channel
}

/// A channel's Posts: text, pictures, polls and shared videos, a page at a time, like the
/// Posts tab on Android.
struct ChannelPostsView: View {
    let channel: Channel

    @State private var posts: [ChannelPost] = []
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var nextPageFailed = false
    @State private var attempt = 0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(posts) { PostCard(post: $0) }
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let errorMessage {
                    LoadFailed(title: "Couldn't Load Posts", message: errorMessage) { attempt += 1 }
                } else if posts.isEmpty {
                    ContentUnavailableView("No Posts", systemImage: "text.bubble", description: Text("\(channel.name) hasn't posted here."))
                } else if let token = continuation {
                    if nextPageFailed {
                        Button("Couldn't load more. Try Again") { nextPageFailed = false }
                            .frame(maxWidth: .infinity).padding()
                    } else {
                        LoadMoreRow { await loadMore(token) }.id(token)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .pageSelection()
        .navigationTitle("\(channel.name) Posts")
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

struct PostCard: View {
    let post: ChannelPost
    /// Set where the author isn't the page you're on.
    var opensAuthor = false
    @State private var showsComments = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AsyncImage(url: post.avatarURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Circle().fill(.quaternary)
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                VStack(alignment: .leading) {
                    if opensAuthor && !post.authorChannelId.isEmpty {
                        NavigationLink(value: Channel(id: post.authorChannelId, name: post.authorName, thumbnailURL: post.avatarURL)) {
                            Text(post.authorName).fontWeight(.semibold)
                        }
                        .buttonStyle(.plain)
                        .clickable()
                    } else {
                        Text(post.authorName).fontWeight(.semibold)
                    }
                    Text(post.publishedText).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !post.text.isEmpty {
                Text(post.text).selectableText().fixedSize(horizontal: false, vertical: true)
            }
            if !post.imageURLs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(post.imageURLs, id: \.self) { url in
                            AsyncImage(url: url) { image in
                                image.resizable().aspectRatio(contentMode: .fit)
                            } placeholder: {
                                Rectangle().fill(.quaternary).frame(width: 300, height: 200)
                            }
                            .frame(maxHeight: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            ForEach(post.pollChoices, id: \.self) { choice in
                Text(choice)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
            if let video = post.video {
                NavigationLink(value: video) { VideoCard(video: video) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 360)
            }
            HStack(spacing: 14) {
                if !post.likeText.isEmpty { Label(post.likeText, systemImage: "hand.thumbsup") }
                Button { showsComments = true } label: {
                    Label(post.commentText.isEmpty ? "Comments" : post.commentText, systemImage: "bubble.left")
                }
                .buttonStyle(.plain)
                .clickable()
                .tooltip("Comments")
                if let link = URL(string: "https://www.youtube.com/post/\(post.id)") {
                    ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }
                        .buttonStyle(.plain)
                        .tooltip("Share")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding()
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showsComments) { PostCommentsSheet(post: post) }
    }
}

/// The comments under a community post, a page at a time.
private struct PostCommentsSheet: View {
    let post: ChannelPost

    @Environment(\.dismiss) private var dismiss
    @State private var comments: [Comment] = []
    @State private var nextToken: String?
    @State private var isLoading = true
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Comments").font(.title3.bold())
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(comments) { CommentRow(comment: $0, isShort: false, isPost: true) }
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else if failed {
                        Text("Couldn't load comments.").foregroundStyle(.secondary)
                    } else if let nextToken {
                        LoadMoreRow { await more(nextToken) }.id(nextToken)
                    } else if comments.isEmpty {
                        Text("No comments").foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
        }
        .frame(width: 560, height: 560)
        .task {
            do {
                let page = try await SharedEngine.postComments(post)
                comments = page.comments
                nextToken = page.continuation
            } catch {
                if Task.isCancelled { return }
                failed = true
            }
            isLoading = false
        }
    }

    private func more(_ token: String) async {
        do {
            let page = try await SharedEngine.postCommentsContinuation(token)
            var seen = Set(comments.map(\.id))
            comments += page.comments.filter { seen.insert($0.id).inserted }
            nextToken = page.comments.isEmpty ? nil : page.continuation
        } catch is CancellationError {
        } catch {
            nextToken = nil
            failed = true
        }
    }
}
