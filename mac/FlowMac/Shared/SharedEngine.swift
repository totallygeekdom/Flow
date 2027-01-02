import Foundation
import VideoToolbox
import FlowCore
import FlowShared

/// The bridge to Flow's shared Kotlin core: the Android app's own YouTube code,
/// compiled for the Mac (see mac/SharedCore). Kotlin `suspend` functions show up
/// in Swift as `async throws`, so calling them looks like any other Swift API.
///
/// It's the app's only YouTube engine: search, related videos, comments,
/// playlists, channels, Shorts, Explore, Home recommendations and Subscriptions all go through it.
/// YouTube won't play a video, in the words Android's player uses.
struct PlayerRefusal: LocalizedError {
    let title: String
    let hint: String
    /// A new YouTube session may get past it.
    let offersSessionReset: Bool
    /// It will still be refused later, so lists can hide the video.
    let lasting: Bool

    var errorDescription: String? { title }
}

enum SharedEngine {
    // MARK: Calls views use

    /// Related videos and the comments token for a video.
    static func watchNext(videoId: String) async throws -> CoreWatchNext {
        let next = try await FlowYouTube.shared.watchNext(videoId: videoId)
        var found = CoreWatchNext(
            related: next.related.map(video(from:)),
            commentsToken: next.commentsToken,
            chapters: next.chapters.map {
                CoreChapter(title: $0.title, start: Double($0.startSeconds), thumbnailURL: $0.thumbnailUrl.flatMap(URL.init(string:)))
            },
            likeCount: next.likeCount.map { Int($0.int64Value) }
        )
        found.relatedContinuation = next.relatedContinuation
        found.commentsTurnedOff = next.commentsTurnedOff
        found.subscriberText = next.subscriberText
        found.shelves = next.shelves.map(shelf(from:))
        found.hashtags = next.hashtags
        found.extras.songs = next.songs.map {
            DescriptionExtras.Song(title: $0.title, artist: $0.artist, album: $0.album,
                                   thumbnailURL: URL(string: $0.thumbnailUrl), videoId: $0.videoId)
        }
        found.extras.songsTitle = next.songsTitle
        found.extras.videos = next.videoCards.map {
            DescriptionExtras.LinkedVideo(videoId: $0.videoId, start: Double($0.startSeconds), title: $0.title)
        }
        found.extras.disclosureTitle = next.disclosureTitle
        found.extras.disclosureText = next.disclosureText
        found.liveChatToken = next.liveChatToken
        found.chatReplayToken = next.chatReplayToken
        found.heatmap = next.heatmap.map { map in
            Heatmap(
                points: map.points.map { Heatmap.Point(seconds: $0.seconds, intensity: $0.intensity) },
                peak: map.peakEnd > map.peakStart && map.peakStart >= 0 ? map.peakStart...map.peakEnd : nil,
                peakLabel: map.peakLabel
            )
        }
        return found
    }

    /// YouTube refused to serve this stream, so the next player request asks a different client.
    static func moreRelated(_ continuation: String) async throws -> (videos: [CoreVideo], continuation: String?, shelves: [FlowCore.RelatedShelf]) {
        let page = try await FlowYouTube.shared.moreRelated(continuation: continuation)
        return (page.videos.map(video(from:)), page.continuation, page.shelves.map(shelf(from:)))
    }

    private static func shelf(from shared: SharedRelatedShelf) -> FlowCore.RelatedShelf {
        let content: FlowCore.RelatedShelf.Content = shared.playlist.map { list in
            .playlist(CorePlaylist(
                id: list.id,
                title: list.title,
                videoCount: list.videoCount > 0 ? Int(list.videoCount) : nil,
                thumbnailURL: URL(string: list.thumbnailUrl)
            ), byline: shared.byline)
        } ?? .shorts(title: shared.shortsTitle, shared.shorts.map(video(from:)))
        return RelatedShelf(after: Int(shared.after), content: content)
    }

    static func collaborators(videoId: String) async -> [Collaborator] {
        let found = (try? await FlowYouTube.shared.videoCollaborators(videoId: videoId)) ?? []
        return found.map {
            Collaborator(
                id: $0.channelId, name: $0.name, avatarURL: URL(string: $0.thumbnailUrl),
                subscriberText: $0.subscriberCountText.isEmpty ? nil : $0.subscriberCountText
            )
        }
    }

    static func resetSession() {
        FlowPlayer.shared.resetSession()
    }

    /// The address `text` stands for, or nil when it isn't one.
    static func serverAddress(_ text: String) -> String? {
        FlowInstance.shared.normalizeUrl(text: text)
    }

    /// Why an Invidious or Piped server won't do, in Android's words; nil when it plays a video.
    static func serverProblem(_ url: String, kind: String) async -> String? {
        let found = try? await FlowInstance.shared.check(url: url, kind: kind)
        switch found {
        case .some(.works): return nil
        case .some(.notAnInstance): return "No Invidious or Piped API answers here. Check the type and address."
        case .some(.refused): return "This server refused the request. Its owner may have turned off app access."
        case .some(.noStreams): return "This server answers but gives no video. Invidious needs its companion service for that."
        case .some(.notRelaying): return "This server lists videos but doesn't pass them on"
        default: return "Couldn't reach this server"
        }
    }

    static func reportRefused(_ streamURL: URL, videoId: String) {
        FlowPlayer.shared.reportRefused(streamUrl: streamURL.absoluteString, videoId: videoId)
    }

    /// Forgets the anonymous visitor id, so the next player request starts a fresh one.
    static func resetVisitor() {
        FlowPlayer.shared.resetVisitor()
    }

    static func hlsMaster(_ url: URL, userAgent: String) async -> String? {
        try? await FlowHls.shared.master(url: url.absoluteString, userAgent: userAgent)
    }

    /// The HLS master playlist with only the chosen quality in it; nil when it can't be cut down.
    static func pinnedPlaylist(_ master: String, quality: Int, live: Bool) -> PinnedHls? {
        FlowHls.shared.pin(master: master, target: Int32(quality), live: live, decoders: decoders)
    }

    static func hlsQualities(_ master: String) -> [HlsQuality] {
        FlowHls.shared.qualities(master: master, decoders: decoders)
    }

    /// Apple Silicon decodes VP9 once asked to; AV1 only from the M3 on.
    private static let decoders: HlsDecoders = {
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
        return HlsDecoders(vp9: VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9),
                           av1: VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1))
    }()

    /// Everything needed to play a video: details, stream URLs and the caption list.
    static func player(videoId: String) async throws -> CorePlayerInfo {
        let answer = try await FlowPlayer.shared.player(videoId: videoId)
        if let refusal = answer.refusal {
            guard let error = answer.error else { throw InnerTubeError.unplayable(reason: refusal) }
            throw PlayerRefusal(
                title: error.title, hint: error.hint,
                offersSessionReset: error.offersSessionReset, lasting: error.lasting
            )
        }
        let captions = SharedCaptions.tracks(from: answer)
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
            captionTracks: captions.tracks
        )
        info.automaticCaption = captions.automatic
        info.storyboardSpec = answer.storyboardSpec
        info.loudnessGainDb = answer.loudnessGainDb
        info.dataUse = answer.dataUse.map { (Int($0.height), $0.bytes) }
        info.userAgent = answer.userAgent
        info.passedOver = answer.passedOver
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
        format.isStableVolume = stream.isStableVolume
        format.loudnessGainDb = stream.loudnessGainDb
        format.fps = stream.fps > 0 ? Int(stream.fps) : nil
        format.audioTrackID = stream.audioTrackId.isEmpty ? nil : stream.audioTrackId
        format.audioTrackName = stream.audioTrackName.isEmpty ? nil : stream.audioTrackName
        format.sampleRate = stream.sampleRate > 0 ? Int(stream.sampleRate) : nil
        format.contentLength = stream.contentLength > 0 ? stream.contentLength : nil
        return format
    }

    /// A page of comments.
    static func comments(_ token: String) async throws -> CoreCommentsPage {
        return commentsPage(from: try await FlowYouTube.shared.comments(token: token))
    }

    static func coreComments(_ found: [SharedComment]) -> [CoreComment] {
        commentsPage(from: SharedCommentPage(comments: found, continuation: nil, totalText: nil, sorts: [])).comments
    }

    static func oldestComments(newestToken: String, reel: Bool = false) async throws -> (comments: [CoreComment], capped: Bool) {
        let result = try await FlowYouTube.shared.videoCommentsOldest(newestToken: newestToken, reel: reel)
        let page = SharedCommentPage(comments: result.comments, continuation: nil, totalText: nil, sorts: [])
        return (commentsPage(from: page).comments, result.capped)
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
            wholeImageURLs: post.wholeImageUrls.compactMap(URL.init(string:)),
            video: post.video.map(video(from:)),
            playlist: post.playlist.map {
                CorePlaylist(id: $0.id, title: $0.title, videoCount: Int($0.videoCount), thumbnailURL: URL(string: $0.thumbnailUrl))
            },
            pollChoices: post.pollChoices.map {
                PostPollChoice(text: $0.text, imageURL: URL(string: $0.imageUrl), votesText: $0.votesText,
                               ratio: $0.voteRatio >= 0 ? $0.voteRatio : nil)
            },
            pollTotalText: post.pollTotalText,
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
        var result = CoreCommentsPage(
            comments: page.comments.map { shared -> CoreComment in
                var comment = CoreComment(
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
                if !shared.imageUrl.isEmpty {
                    comment.imageURL = URL(string: shared.imageUrl)
                    comment.imageWidth = Int(shared.imageWidth)
                    comment.imageHeight = Int(shared.imageHeight)
                }
                if shared.timedSeconds >= 0 { comment.timedSeconds = Int(shared.timedSeconds) }
                comment.emojis = shared.emojis.compactMap { emoji in
                    URL(string: emoji.url).map { CommentEmoji(start: Int(emoji.start), length: Int(emoji.length), url: $0) }
                }
                if shared.isPinned {
                    comment.pinnedText = shared.pinnedByText.isEmpty ? "Pinned by creator" : shared.pinnedByText
                }
                return comment
            },
            countText: page.totalText,
            continuation: page.continuation
        )
        result.sorts = page.sorts.map { CommentSort(title: $0.title, token: $0.token) }
        return result
    }

    /// The rows of a reply thread, as Android lays them out.
    static func threadRows(_ replies: [FlowCore.Comment], hasMore: Bool, unfolded: Set<String>) -> [ThreadRow] {
        let shared = replies.map { SharedReply(id: $0.id, author: $0.author, text: $0.text) }
        return FlowCommentThreads.shared.rows(replies: shared, hasMore: hasMore, unfolded: Array(unfolded)).map { row in
            ThreadRow(kind: ThreadRow.Kind(rawValue: row.kind) ?? .reply, id: row.id, count: Int(row.count),
                      lines: ThreadLines(column: Int(row.column), elbowFrom: Int(row.elbowFrom),
                                         through: row.through.map(\.intValue),
                                         ownLine: row.ownLine >= 0 ? Int(row.ownLine) : nil))
        }
    }

    static func originalPostImage(_ url: URL) -> URL {
        URL(string: FlowCommentThreads.shared.originalPostImage(url: url.absoluteString)) ?? url
    }

    /// The words of a comment search, as Android reads them.
    static func commentSearchTerms(_ query: String) -> [String] { FlowCommentSearch.shared.terms(query: query) }

    static func commentMatches(author: String, text: String, terms: [String]) -> Bool {
        FlowCommentSearch.shared.matches(author: author, text: text, terms: terms)
    }

    /// Where `terms` are in `text`, in UTF-16 offsets.
    static func commentFinds(_ text: String, terms: [String]) -> [Range<Int>] {
        FlowCommentSearch.shared.found(text: text, terms: terms).map { Int($0.start)..<Int($0.end) }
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
        var video = CoreVideo(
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
        video.isLiveOrUpcoming = shared.isLive || shared.isUpcoming
        return video
    }
}

/// Android's Timed list, read a step at a time. Kotlin's types stay in this folder: beside
/// FlowCore's they make names like `Comment` ambiguous.
@MainActor
final class TimedCommentsReader {
    private let reader: SharedTimedComments

    init(newestToken: String, topToken: String, reel: Bool) {
        reader = SharedTimedComments(newestToken: newestToken, topToken: topToken, reel: reel)
    }

    var hasMore: Bool { reader.hasMore }

    /// All of it so far, latest first.
    func step() async throws -> [CoreComment] {
        SharedEngine.coreComments(try await reader.step())
    }
}
