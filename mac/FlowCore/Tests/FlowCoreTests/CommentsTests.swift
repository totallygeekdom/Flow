import XCTest
@testable import FlowCore

final class CommentsTests: XCTestCase {
    func testFirstTokenComesFromCommentSection() throws {
        let json = try JSON(data: Data(#"""
        {"contents":{"twoColumnWatchNextResults":{"results":{"results":{"contents":[
          {"itemSectionRenderer":{"sectionIdentifier":"other","contents":[
            {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"WRONG"}}}}]}},
          {"itemSectionRenderer":{"sectionIdentifier":"comment-item-section","contents":[
            {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"COMMENTS"}}}}]}}
        ]}}}}}
        """#.utf8))
        XCTAssertEqual(CommentParser.firstToken(in: json), "COMMENTS")
    }

    func testEntityCommentsKeepThreadOrder() throws {
        let json = try JSON(data: Data(#"""
        {"onResponseReceivedEndpoints":[
          {"reloadContinuationItemsCommand":{"continuationItems":[
            {"commentsHeaderRenderer":{"countText":{"runs":[{"text":"1,234"},{"text":" Comments"}]}}}]}},
          {"reloadContinuationItemsCommand":{"continuationItems":[
            {"commentThreadRenderer":{"commentViewModel":{"commentViewModel":{"commentId":"c2"}}}},
            {"commentThreadRenderer":{"commentViewModel":{"commentViewModel":{"commentId":"c1"}}}},
            {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"PAGE2"}}}}]}}],
         "frameworkUpdates":{"entityBatchUpdate":{"mutations":[
           {"payload":{"commentEntityPayload":{"properties":{"commentId":"c1","content":{"content":"First"},"publishedTime":"2 days ago"},
             "author":{"displayName":"@alice","channelId":"UCa","avatarThumbnailUrl":"https://x/a.jpg"},
             "toolbar":{"likeCountNotliked":"1.2K","replyCount":"3"}}}},
           {"payload":{"commentEntityPayload":{"properties":{"commentId":"c2","content":{"content":"Second"}},
             "author":{"displayName":"@bob"},"toolbar":{"likeCountNotliked":" ","replyCount":""}}}}]}}}
        """#.utf8))
        let page = CommentParser.page(from: json)
        XCTAssertEqual(page.comments.map(\.id), ["c2", "c1"])
        XCTAssertEqual(page.countText, "1,234 Comments")
        XCTAssertEqual(page.continuation, "PAGE2")
        let alice = page.comments[1]
        XCTAssertEqual(alice.author, "@alice")
        XCTAssertEqual(alice.authorChannelId, "UCa")
        XCTAssertEqual(alice.likeText, "1.2K")
        XCTAssertEqual(alice.replyCount, 3)
        XCTAssertEqual(alice.publishedText, "2 days ago")
        XCTAssertNil(page.comments[0].likeText)
        XCTAssertEqual(page.comments[0].replyCount, 0)
    }

    func testLegacyCommentRenderer() throws {
        let json = try JSON(data: Data(#"""
        {"items":[{"commentThreadRenderer":{"comment":{"commentRenderer":{"commentId":"old",
          "contentText":{"runs":[{"text":"Hi "},{"text":"there"}]},"authorText":{"simpleText":"@carol"},
          "publishedTimeText":{"runs":[{"text":"1 year ago"}]},"voteCount":{"simpleText":"5"},"replyCount":2}}}}]}
        """#.utf8))
        let comments = CommentParser.comments(from: json)
        XCTAssertEqual(comments.count, 1)
        XCTAssertEqual(comments[0].text, "Hi there")
        XCTAssertEqual(comments[0].likeText, "5")
        XCTAssertEqual(comments[0].replyCount, 2)
    }

    func testLockupSortsMetadataByKind() throws {
        // A channel's own Videos tab leaves the channel name out.
        let json = try JSON(data: Data(#"""
        {"contentType":"LOCKUP_CONTENT_TYPE_VIDEO","contentId":"v1",
         "metadata":{"lockupMetadataViewModel":{"title":{"content":"T"},
           "metadata":{"contentMetadataViewModel":{"metadataRows":[{"metadataParts":[
             {"text":{"content":"12K views"}},{"text":{"content":"3 days ago"}}]}]}}}}}
        """#.utf8))
        let video = try XCTUnwrap(RelatedParser.lockupVideo(from: json))
        XCTAssertEqual(video.channelName, "")
        XCTAssertEqual(video.viewCount, 12_000)
        XCTAssertEqual(video.publishedText, "3 days ago")
    }

    func testPlaylistTotalFromHeader() throws {
        let header = try JSON(data: Data(#"""
        {"pageHeaderRenderer":{"content":{"pageHeaderViewModel":{"metadata":{"contentMetadataViewModel":{"metadataRows":[
          {"metadataParts":[{"text":{"content":"Playlist"}},{"text":{"content":"162 videos"}},{"text":{"content":"1,000 views"}}]}]}}}}}}
        """#.utf8))
        XCTAssertEqual(PlaylistParser.totalCount(in: header), 162)
        XCTAssertNil(PlaylistParser.totalCount(in: try JSON(data: Data(#"{"content":"my videos"}"#.utf8))))
    }
}
