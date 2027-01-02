import FlowCore
import SwiftUI

/// The Saved comments page's place in the navigation stack.
struct SavedCommentsPage: Hashable {}

extension EnvironmentValues {
    /// What the comments below were written under; a comment can be saved only where this is set.
    @Entry var commentTarget: SavedCommentTarget?
}

extension SavedCommentTarget {
    init(_ video: Video, isShort: Bool) {
        self.init(id: video.id, kind: isShort ? .short : .video, title: video.title,
                  channelName: video.channelName, channelId: video.channelId ?? "",
                  thumbnailURL: video.thumbnailURL, duration: video.duration ?? 0)
    }
}

/// Every comment kept on this Mac. One opens what it was written under, with its comments on Saved.
struct SavedCommentsView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @State private var query = ""

    private var all: [SavedComment] { library.data.savedComments }

    var body: some View {
        let shown = all.matching(query)
        Group {
            if all.isEmpty {
                ContentUnavailableView("No saved comments", systemImage: "hand.thumbsup",
                                       description: Text("Click the thumb on a comment to keep it on this Mac"))
            } else if shown.isEmpty {
                ContentUnavailableView("No saved comments match", systemImage: "magnifyingglass")
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(shown) { card($0) }
                    }
                    .padding(20)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Saved comments")
        .searchable(text: $query, placement: .toolbar, prompt: "Search saved comments")
    }

    private func card(_ saved: SavedComment) -> some View {
        let comment = saved.row
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CommentAvatar(url: comment.avatarURL)
                VStack(alignment: .leading) {
                    Text(comment.author).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let published = comment.publishedText {
                        Text(published).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                IconButton("Remove saved comment", systemImage: "hand.thumbsup.fill") {
                    library.removeSavedComment(saved)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tint)
                .clickable()
            }
            if !comment.text.isEmpty {
                Text(comment.text).lineLimit(6)
            }
            if let image = comment.imageURL, comment.imageWidth > 0, comment.imageHeight > 0 {
                CommentImageView(url: image, ratio: Double(comment.imageWidth) / Double(comment.imageHeight))
            }
            Button { open(saved) } label: { target(saved) }
                .buttonStyle(.plain)
                .hoverHelp(saved.kind == .post ? "Open the channel's posts" : "Open with its comments")
                .clickable()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func target(_ saved: SavedComment) -> some View {
        HStack(spacing: 10) {
            let picture = URL(string: saved.targetThumbnailUrl)
            if saved.kind == .post {
                CommentAvatar(url: picture)
            } else {
                AsyncImage(url: picture) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
                    .frame(width: 80, height: 45)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(!saved.targetTitle.isEmpty ? saved.targetTitle : saved.kind == .post ? "Post" : "Video")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                if !saved.targetChannelName.isEmpty {
                    Text(saved.targetChannelName).font(.caption).lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func open(_ saved: SavedComment) {
        // The Mac has no page for one post: its channel's posts are the nearest thing.
        if saved.kind == .post {
            guard !saved.targetChannelId.isEmpty else { return }
            appState.path.append(ChannelPosts(channel: Channel(id: saved.targetChannelId, name: saved.targetChannelName)))
            return
        }
        let video = Video(id: saved.targetId, title: saved.targetTitle, channelName: saved.targetChannelName,
                          channelId: saved.targetChannelId.isEmpty ? nil : saved.targetChannelId,
                          duration: saved.targetDurationSeconds > 0 ? TimeInterval(saved.targetDurationSeconds) : nil,
                          thumbnailURL: URL(string: saved.targetThumbnailUrl))
        appState.savedCommentsRequest = saved.targetId
        if saved.kind == .short {
            appState.openShorts(ShortsSelection(shorts: [video], index: 0))
        } else {
            appState.open(video)
        }
    }
}
