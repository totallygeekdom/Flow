import FlowShared
import Foundation
import Observation

/// A message of a stream's chat.
struct ChatMessage: Identifiable, Equatable {
    /// A run of the text; a custom emoji has a picture, and its shortcut as `text`.
    struct Segment: Equatable {
        let text: String
        let emojiURL: URL?
    }

    let id: String
    let author: String
    let photoURL: URL?
    let segments: [Segment]
    let timestamp: String?
    let isSuperChat: Bool
    let isMembership: Bool
    let isOwner: Bool
    let isModerator: Bool
    let isVerified: Bool
    let isMember: Bool
    let badgeURL: URL?
    let amount: String?
    /// Packed ARGB, or 0.
    let colour: UInt32
    let headerColour: UInt32
}

/// Android's live chat or chat replay for one video (mac/SharedCore's FlowLiveChat). Nothing is
/// requested while its panel is hidden.
@MainActor @Observable
final class LiveChatModel {
    private(set) var messages: [ChatMessage] = []
    private(set) var isLoading = false

    @ObservationIgnored private var chat: SharedLiveChat?
    @ObservationIgnored private var videoId = ""
    @ObservationIgnored private var token = ""

    func start(videoId: String, token: String, isReplay: Bool, visible: Bool) {
        guard videoId != self.videoId || token != self.token else { return }
        stop()
        self.videoId = videoId
        self.token = token
        let chat = SharedLiveChat()
        chat.observe { [weak self] shared, loading in
            MainActor.assumeIsolated {
                self?.messages = shared.map(Self.message)
                self?.isLoading = loading.boolValue
            }
        }
        chat.start(videoId: videoId, token: token, isReplay: isReplay)
        chat.setPanelVisible(visible: visible)
        self.chat = chat
    }

    /// Whether this is already that video's chat, messages and all.
    func holds(videoId: String, token: String) -> Bool {
        chat != nil && videoId == self.videoId && token == self.token
    }

    func setVisible(_ visible: Bool) {
        chat?.setPanelVisible(visible: visible)
    }

    /// Where the video is, which paces a replay.
    func report(isPlaying: Bool, position: Double) {
        chat?.setPlayback(videoId: videoId, isPlaying: isPlaying, positionMs: Int64(position * 1000))
    }

    func stop() {
        chat?.close()
        chat = nil
        videoId = ""
        token = ""
        messages = []
        isLoading = false
    }

    private static func message(_ shared: SharedChatMessage) -> ChatMessage {
        ChatMessage(
            id: shared.id,
            author: shared.author,
            photoURL: shared.authorPhotoUrl.flatMap(URL.init(string:)),
            segments: shared.segments.map {
                ChatMessage.Segment(text: $0.text, emojiURL: $0.emojiImageUrl.flatMap(URL.init(string:)))
            },
            timestamp: shared.timestamp,
            isSuperChat: shared.isSuperChat,
            isMembership: shared.isMembership,
            isOwner: shared.isOwner,
            isModerator: shared.isModerator,
            isVerified: shared.isVerified,
            isMember: shared.isMember,
            badgeURL: shared.memberBadgeUrl.flatMap(URL.init(string:)),
            amount: shared.superChatAmount,
            colour: UInt32(truncatingIfNeeded: shared.superChatArgb),
            headerColour: UInt32(truncatingIfNeeded: shared.superChatHeaderArgb))
    }
}
