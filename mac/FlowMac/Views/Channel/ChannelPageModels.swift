import Foundation
import FlowCore

struct ChannelScreenInfo {
    let header: ChannelHeaderInfo
    let tabs: [ChannelPageTab]
}

/// Android's channel header; a text YouTube didn't send is "".
struct ChannelHeaderInfo {
    let channel: Channel
    let handle: String
    let avatarURL: URL?
    let bannerURL: URL?
    let videoCountText: String
    let about: String
    let links: [ChannelLinkInfo]
    let joinedText: String
    let viewsText: String
    let countryText: String
    let canonicalURL: String
}

struct ChannelLinkInfo {
    let title: String
    let displayText: String
    let url: URL?
    let iconURL: URL?
}

/// One tab the channel published, or About. `kind` is Android's name for it.
struct ChannelPageTab: Equatable {
    let kind: String
    let title: String
    let params: String

    /// Only videos and Shorts have a watched state.
    var hasWatchFilter: Bool { kind == "Videos" || kind == "Shorts" || kind == "Live" }

    var emptyText: String {
        switch kind {
        case "Shorts": "No Shorts"
        case "Live": "No Live Videos"
        case "Playlists", "Podcasts", "Courses": "No Playlists"
        default: "No Videos"
        }
    }
}

enum PageItem: Identifiable {
    case video(Video)
    case short(Video)
    case playlist(Playlist)
    case channel(Channel)
    case post(ChannelPost)

    var id: String {
        switch self {
        case .video(let video): "v_\(video.id)"
        case .short(let video): "s_\(video.id)"
        case .playlist(let playlist): "p_\(playlist.id)"
        case .channel(let channel): "c_\(channel.id)"
        case .post(let post): "b_\(post.id)"
        }
    }
}

struct PageShelf: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let isList: Bool
    let items: [PageItem]
    let collapsedCount: Int?
    /// Where the arrow leads, when there is one.
    let moreTab: Int?
    let morePlaylistId: String?
}

struct PageFilterOption {
    let label: String
    let isSelected: Bool
    let token: String
    let params: String
}

struct PageFilterGroup {
    let title: String
    /// A sort menu; otherwise a row of chips.
    let isDropdown: Bool
    let options: [PageFilterOption]
}

struct ChannelItemsPage {
    let items: [PageItem]
    let continuation: String?
    let filters: [PageFilterGroup]
}

struct ChannelTabPages {
    let page: (String?) async throws -> ChannelItemsPage
}
