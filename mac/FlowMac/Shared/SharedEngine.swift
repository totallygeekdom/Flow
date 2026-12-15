import Foundation
import FlowCore
import FlowShared

/// The bridge to Flow's shared Kotlin core: the Android app's own YouTube code,
/// compiled for the Mac (see mac/SharedCore). Kotlin `suspend` functions show up
/// in Swift as `async throws`, so calling them looks like any other Swift API.
///
/// While the shared core is new, it's opt-in from Settings, and the Swift client in
/// FlowCore stays as the default.
enum SharedEngine {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "useSharedEngine") }

    /// One page of video results, and the token for the next.
    static func searchVideos(_ query: String, continuation: String? = nil, params: String? = nil) async throws -> CoreSearchResults {
        let page = try await FlowYouTube.shared.searchVideos(query: query, continuation: continuation, params: params)
        var results = CoreSearchResults(
            channels: page.channels.map {
                CoreChannel(
                    id: $0.id,
                    name: $0.name,
                    thumbnailURL: URL(string: $0.thumbnailUrl),
                    subscriberText: $0.subscriberCount > 0
                        ? "\(Int($0.subscriberCount).formatted(.number.notation(.compactName))) subscribers" : nil
                )
            },
            shorts: page.videos.filter(\.isShort).map(video(from:)),
            playlists: page.playlists.map {
                CorePlaylist(
                    id: $0.id,
                    title: $0.title,
                    channelName: "",
                    videoCount: $0.videoCount > 0 ? Int($0.videoCount) : nil,
                    thumbnailURL: URL(string: $0.thumbnailUrl)
                )
            },
            videos: page.videos.filter { !$0.isShort }.map(video(from:)),
            filterGroups: page.filterGroups.map { group in
                CoreSearchFilterGroup(
                    title: group.title,
                    options: group.options.map { CoreSearchFilterOption(label: $0.label, params: $0.params, isSelected: $0.selected) }
                )
            }
        )
        results.continuation = page.continuation
        return results
    }

    static func suggestions(for query: String) async throws -> [String] {
        try await FlowYouTube.shared.suggestions(query: query)
    }

    // MARK: Routed calls
    // Each of these uses the shared core when the toggle is on and FlowCore's Swift
    // client otherwise, so views call one function and don't care which engine runs.

    /// Related videos and the comments token for a video.
    static func watchNext(videoId: String) async throws -> CoreWatchNext {
        guard isEnabled else { return try await InnerTube.shared.watchNext(videoId: videoId) }
        let next = try await FlowYouTube.shared.watchNext(videoId: videoId)
        return CoreWatchNext(
            related: next.related.map(video(from:)),
            commentsToken: next.commentsToken,
            chapters: next.chapters.map {
                CoreChapter(title: $0.title, start: Double($0.startSeconds), thumbnailURL: $0.thumbnailUrl.flatMap(URL.init(string:)))
            }
        )
    }

    /// A page of comments.
    static func comments(_ token: String) async throws -> CoreCommentsPage {
        guard isEnabled else { return try await InnerTube.shared.comments(token) }
        return commentsPage(from: try await FlowYouTube.shared.comments(token: token))
    }

    /// The Shorts feed, or its next stretch. Always the shared engine: FlowCore has no Shorts feed.
    static func shortsFeed(continuation: String? = nil) async throws -> (shorts: [CoreVideo], continuation: String?) {
        let page = try await FlowYouTube.shared.shortsFeed(continuation: continuation)
        return (page.videos.map(video(from:)), page.continuation)
    }

    /// A channel's community posts, or the next page. Always the shared engine.
    static func channelPosts(_ channel: CoreChannel, continuation: String? = nil) async throws -> (posts: [ChannelPost], continuation: String?) {
        let page = try await FlowYouTube.shared.channelPosts(
            channelId: channel.id,
            channelName: channel.name,
            avatarUrl: channel.thumbnailURL?.absoluteString ?? "",
            continuation: continuation
        )
        let posts = page.posts.map { post in
            ChannelPost(
                id: post.id,
                authorName: post.authorName,
                avatarURL: URL(string: post.authorAvatarUrl),
                text: post.text,
                imageURLs: post.imageUrls.compactMap(URL.init(string:)),
                video: post.video.map(video(from:)),
                pollChoices: post.pollChoices,
                likeText: post.likeCountText,
                commentText: post.commentCountText,
                publishedText: post.publishedTimeText
            )
        }
        return (posts, page.continuation)
    }

    /// A Short's title and channel, for Shorts that arrived without them.
    static func shortDetails(id: String) async -> CoreVideo? {
        guard let details = try? await FlowYouTube.shared.shortDetails(videoId: id) else { return nil }
        return video(from: details)
    }

    /// Replies under a comment, or their next page. Only the shared engine gives
    /// comments a `repliesToken`, so this always uses it.
    static func commentReplies(_ token: String) async throws -> CoreCommentsPage {
        commentsPage(from: try await FlowYouTube.shared.commentReplies(token: token))
    }

    private static func commentsPage(from page: SharedCommentPage) -> CoreCommentsPage {
        CoreCommentsPage(
            comments: page.comments.map { shared in
                CoreComment(
                    id: shared.id,
                    author: shared.author,
                    authorChannelId: shared.authorChannelId.isEmpty ? nil : shared.authorChannelId,
                    avatarURL: URL(string: shared.avatarUrl),
                    text: shared.text,
                    publishedText: shared.publishedTime.isEmpty ? nil : shared.publishedTime,
                    likeText: shared.likeCountText.isEmpty || shared.likeCountText == "0" ? nil : shared.likeCountText,
                    replyCount: Int(shared.replyCount),
                    repliesToken: shared.repliesToken
                )
            },
            countText: page.totalText,
            continuation: page.continuation
        )
    }

    /// A playlist's first page (`continuation` nil) or a later one.
    static func playlist(id: String, continuation: String? = nil) async throws -> CorePlaylistPage {
        guard isEnabled else {
            if let continuation { return try await InnerTube.shared.playlistMore(continuation) }
            return try await InnerTube.shared.playlist(id: id)
        }
        let page = try await FlowYouTube.shared.playlist(playlistId: id, continuation: continuation)
        let details = CorePlaylist(
            id: id,
            title: page.title ?? "",
            channelName: page.ownerName ?? "",
            videoCount: page.videoCount >= 0 ? Int(page.videoCount) : nil,
            thumbnailURL: page.thumbnailUrl.flatMap(URL.init(string:))
        )
        return CorePlaylistPage(playlist: details, videos: page.videos.map(video(from:)), continuation: page.continuation)
    }

    /// A channel tab's first page.
    static func channel(id: String, tab: ChannelTab, knownName: String = "") async throws -> CoreChannelPage {
        guard isEnabled else { return try await InnerTube.shared.channel(id: id, tab: tab) }
        let page = try await FlowYouTube.shared.channelTab(channelId: id, channelName: knownName, tab: sharedTab(tab), continuation: nil)
        return channelPage(page, channel: CoreChannel(id: id, name: knownName))
    }

    /// The next page of a channel tab.
    static func channelMore(_ channel: CoreChannel, tab: ChannelTab, token: String) async throws -> CoreChannelPage {
        guard isEnabled else { return try await InnerTube.shared.channelMore(channel, tab: tab, token: token) }
        let page = try await FlowYouTube.shared.channelTab(channelId: channel.id, channelName: channel.name, tab: sharedTab(tab), continuation: token)
        return channelPage(page, channel: channel)
    }

    private static func sharedTab(_ tab: ChannelTab) -> SharedChannelTab {
        switch tab {
        case .videos: .videos
        case .shorts: .shorts
        case .playlists: .playlists
        }
    }

    private static func channelPage(_ page: SharedChannelPage, channel: CoreChannel) -> CoreChannelPage {
        var header = channel
        if let name = page.channelName, !name.isEmpty { header.name = name }
        if let avatar = page.avatarUrl { header.thumbnailURL = URL(string: avatar) }
        if let subscribers = page.subscriberText { header.subscriberText = subscribers }
        return CoreChannelPage(
            channel: header,
            videos: page.videos.map(video(from:)),
            shorts: page.shorts.map { var short = video(from: $0); short.isShort = true; return short },
            playlists: page.playlists.map {
                CorePlaylist(
                    id: $0.id,
                    title: $0.title,
                    channelName: header.name,
                    videoCount: $0.videoCount > 0 ? Int($0.videoCount) : nil,
                    thumbnailURL: URL(string: $0.thumbnailUrl)
                )
            },
            continuation: page.continuation
        )
    }

    static func video(from shared: SharedVideo) -> CoreVideo {
        CoreVideo(
            id: shared.id,
            title: shared.title,
            channelName: shared.channelName,
            channelId: shared.channelId.isEmpty ? nil : shared.channelId,
            duration: shared.durationSeconds > 0 ? TimeInterval(shared.durationSeconds) : nil,
            viewCount: shared.viewCount > 0 ? Int(shared.viewCount) : nil,
            thumbnailURL: URL(string: shared.thumbnailUrl),
            publishedText: shared.uploadDate.isEmpty ? nil : shared.uploadDate,
            isShort: shared.isShort
        )
    }
}
