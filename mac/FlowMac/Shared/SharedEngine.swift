import Foundation
import FlowCore
import FlowShared

/// The bridge to Flow's shared Kotlin core: the Android app's own YouTube code,
/// compiled for the Mac (see mac/SharedCore). Kotlin `suspend` functions show up
/// in Swift as `async throws`, so calling them looks like any other Swift API.
///
/// It's the app's only YouTube engine for browsing: search, related videos, comments,
/// playlists, channels, Shorts, Explore and Home recommendations all go through it.
/// (FlowCore's own client still does playback, downloads and the Subscriptions RSS feed.)
enum SharedEngine {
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

    // MARK: Calls views use

    /// Related videos and the comments token for a video.
    static func watchNext(videoId: String) async throws -> CoreWatchNext {
        let next = try await FlowYouTube.shared.watchNext(videoId: videoId)
        return CoreWatchNext(
            related: next.related.map(video(from:)),
            commentsToken: next.commentsToken,
            chapters: next.chapters.map {
                CoreChapter(title: $0.title, start: Double($0.startSeconds), thumbnailURL: $0.thumbnailUrl.flatMap(URL.init(string:)))
            },
            likeCount: next.likeCount.map { Int($0.int64Value) }
        )
    }

    /// YouTube refused to serve this stream, so the next player request asks a different client.
    static func reportRefused(_ streamURL: URL) {
        FlowPlayer.shared.reportRefused(streamUrl: streamURL.absoluteString)
    }

    /// Forgets the anonymous visitor id, so the next player request starts a fresh one.
    static func resetVisitor() {
        FlowPlayer.shared.resetVisitor()
    }

    /// Everything needed to play a video: details, stream URLs and the caption list.
    static func player(videoId: String) async throws -> CorePlayerInfo {
        let answer = try await FlowPlayer.shared.player(videoId: videoId)
        if let refusal = answer.refusal { throw InnerTubeError.unplayable(reason: refusal) }
        let video = CoreVideo(
            id: answer.videoId,
            title: answer.title,
            channelName: answer.channelName,
            channelId: answer.channelId.isEmpty ? nil : answer.channelId,
            duration: TimeInterval(answer.lengthSeconds),
            viewCount: answer.viewCount >= 0 ? Int(answer.viewCount) : nil,
            thumbnailURL: answer.thumbnailUrl.flatMap(URL.init(string:))
        )
        var info = CorePlayerInfo(
            video: video,
            description: answer.description_,
            isLive: answer.isLive,
            hlsManifestURL: answer.hlsManifestUrl.flatMap(URL.init(string:)),
            muxedFormats: answer.muxedFormats.compactMap(format(from:)),
            adaptiveFormats: answer.adaptiveFormats.compactMap(format(from:)),
            captionTracks: answer.captionTracks.compactMap { track in
                guard let url = URL(string: track.baseUrl) else { return nil }
                var caption = CoreCaptionTrack(languageCode: track.languageCode, name: track.name,
                                               baseURL: url, isAutomatic: track.isAutomatic)
                caption.isTranslatable = track.isTranslatable
                return caption
            },
            captionTranslationLanguages: answer.captionTranslationLanguages
        )
        info.storyboardSpec = answer.storyboardSpec
        info.userAgent = answer.userAgent
        return info
    }

    private static func format(from stream: SharedStream) -> CoreStreamFormat? {
        guard let url = URL(string: stream.url) else { return nil }
        var format = CoreStreamFormat(
            itag: Int(stream.itag),
            url: url,
            mimeType: stream.mimeType,
            bitrate: Int(stream.bitrate),
            width: stream.width > 0 ? Int(stream.width) : nil,
            height: stream.height > 0 ? Int(stream.height) : nil,
            qualityLabel: stream.qualityLabel,
            isDefaultAudioTrack: stream.isDefaultAudioTrack
        )
        format.fps = stream.fps > 0 ? Int(stream.fps) : nil
        return format
    }

    /// A page of comments.
    static func comments(_ token: String) async throws -> CoreCommentsPage {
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
        return (page.posts.map(post(from:)), page.continuation)
    }

    static func post(from post: SharedPost) -> ChannelPost {
        ChannelPost(
            id: post.id,
            authorName: post.authorName,
            authorChannelId: post.authorChannelId,
            avatarURL: URL(string: post.authorAvatarUrl),
            text: post.text,
            imageURLs: post.imageUrls.compactMap(URL.init(string:)),
            video: post.video.map(video(from:)),
            pollChoices: post.pollChoices,
            likeText: post.likeCountText,
            commentText: post.commentCountText,
            publishedText: post.publishedTimeText,
            commentsParams: post.commentsParams
        )
    }

    /// A post's first comments, with its sort menu (Top, then Newest).
    static func postComments(_ post: ChannelPost) async throws -> (page: CoreCommentsPage, sorts: [PostCommentSort]) {
        let page = try await FlowYouTube.shared.postComments(postId: post.id, params: post.commentsParams)
        return (commentsPage(from: page), page.sorts.map { PostCommentSort(title: $0.title, token: $0.token) })
    }

    /// The post's comments oldest first; `capped` when there are older ones still.
    static func oldestPostComments(newestToken: String) async throws -> (comments: [CoreComment], capped: Bool) {
        let result = try await FlowYouTube.shared.postCommentsOldest(newestToken: newestToken)
        let page = SharedCommentPage(comments: result.comments, continuation: nil, totalText: nil, sorts: [])
        return (commentsPage(from: page).comments, result.capped)
    }

    static func postCommentsContinuation(_ token: String) async throws -> CoreCommentsPage {
        commentsPage(from: try await FlowYouTube.shared.postCommentsContinuation(token: token))
    }

    /// Everything about one Short that the feed leaves out; nil when YouTube won't say.
    static func shortInfo(id: String) async -> ShortInfo? {
        guard let short = try? await FlowYouTube.shared.shortDetails(videoId: id) else { return nil }
        var found = video(from: short.video)
        found.isShort = true
        return ShortInfo(
            video: found,
            likeCount: short.likeCount >= 0 ? Int(short.likeCount) : nil,
            commentCount: short.commentCount >= 0 ? Int(short.commentCount) : nil,
            sound: short.soundTitle,
            linkedVideo: short.linkedVideoId.isEmpty ? nil : CoreVideo(
                id: short.linkedVideoId,
                title: short.linkedVideoTitle,
                channelName: found.channelName,
                channelId: found.channelId,
                thumbnailURL: URL(string: "https://i.ytimg.com/vi/\(short.linkedVideoId)/hqdefault.jpg")
            ),
            description: short.description_,
            commentsToken: short.commentsToken,
            commentsTurnedOff: short.commentsTurnedOff
        )
    }

    /// A page of a Short's own comments.
    static func shortComments(_ token: String) async throws -> CoreCommentsPage {
        commentsPage(from: try await FlowYouTube.shared.shortComments(token: token))
    }

    static func shortCommentReplies(_ token: String) async throws -> CoreCommentsPage {
        commentsPage(from: try await FlowYouTube.shared.shortCommentReplies(token: token))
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
        let page = try await FlowYouTube.shared.channelTab(channelId: id, channelName: knownName, tab: sharedTab(tab), continuation: nil)
        return channelPage(page, channel: CoreChannel(id: id, name: knownName))
    }

    /// The next page of a channel tab.
    static func channelMore(_ channel: CoreChannel, tab: ChannelTab, token: String) async throws -> CoreChannelPage {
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
            channelThumbnailURL: shared.channelThumbnailUrl.isEmpty ? nil : URL(string: shared.channelThumbnailUrl),
            publishedText: shared.uploadDate.isEmpty ? nil : shared.uploadDate,
            isShort: shared.isShort
        )
    }
}
