import Foundation
import FlowCore
import FlowShared

/// A channel's page through Android's own tabs, paging and filters (see FlowChannel.kt).
extension SharedEngine {
    static func channelScreen(id: String, showShorts: Bool) async throws -> ChannelScreenInfo {
        let screen = try await FlowChannel.shared.screen(channelId: id, showShorts: showShorts)
        let header = screen.header
        return ChannelScreenInfo(
            header: ChannelHeaderInfo(
                channel: CoreChannel(
                    id: header.id,
                    name: header.name,
                    thumbnailURL: URL(string: header.avatarUrl),
                    subscriberText: header.subscriberText.isEmpty ? nil : header.subscriberText
                ),
                handle: header.handle,
                avatarURL: URL(string: header.avatarUrl),
                bannerURL: URL(string: header.bannerUrl),
                videoCountText: header.videoCountText,
                about: header.description_,
                links: header.links.map {
                    ChannelLinkInfo(title: $0.title, displayText: $0.displayText,
                                    url: URL(string: $0.url), iconURL: URL(string: $0.iconUrl))
                },
                joinedText: header.joinedText,
                viewsText: header.viewsText,
                countryText: header.countryText,
                canonicalURL: header.canonicalUrl
            ),
            tabs: screen.tabs.map { ChannelPageTab(kind: $0.kind, title: $0.title, params: $0.params) }
        )
    }

    static func channelShelves(_ header: ChannelHeaderInfo, tab: ChannelPageTab, tabs: [ChannelPageTab],
                               showShorts: Bool) async throws -> [PageShelf] {
        let shelves = try await FlowChannel.shared.home(
            channelId: header.channel.id,
            channelName: header.channel.name,
            avatarUrl: header.avatarURL?.absoluteString ?? "",
            params: tab.params,
            tabs: tabs.map { SharedChannelTabInfo(kind: $0.kind, title: $0.title, params: $0.params) },
            showShorts: showShorts
        )
        return shelves.enumerated().map { index, shelf in
            PageShelf(
                id: "\(index) \(shelf.id)",
                title: shelf.title,
                subtitle: shelf.subtitle,
                isList: shelf.isList,
                items: shelf.items.compactMap(pageItem(from:)),
                collapsedCount: shelf.collapsedCount > 0 ? Int(shelf.collapsedCount) : nil,
                moreTab: shelf.moreTab >= 0 ? Int(shelf.moreTab) : nil,
                morePlaylistId: shelf.morePlaylistId.isEmpty ? nil : shelf.morePlaylistId
            )
        }
    }

    /// One tab with one sort and watched filter; ask it for pages.
    static func channelTabSession(_ header: ChannelHeaderInfo, tab: ChannelPageTab, params: String, sortToken: String?,
                                  watchState: String, watchedIds: [String]) -> ChannelTabPages {
        let session = SharedChannelTabSession(
            channelId: header.channel.id,
            channelName: header.channel.name,
            avatarUrl: header.avatarURL?.absoluteString ?? "",
            handle: header.handle,
            kind: tab.kind,
            params: params,
            sortToken: sortToken,
            watchState: watchState,
            watchedIds: watchedIds,
            hideMembersOnly: UserDefaults.standard.bool(forKey: "hideMembersOnly")
        )
        return ChannelTabPages { continuation in
            let page = try await session.page(continuation: continuation)
            return ChannelItemsPage(
                items: page.items.compactMap(pageItem(from:)),
                continuation: page.continuation,
                filters: page.filters.map { group in
                    PageFilterGroup(
                        title: group.title,
                        isDropdown: group.isDropdown,
                        options: group.options.map {
                            PageFilterOption(label: $0.label, isSelected: $0.selected, token: $0.token, params: $0.params)
                        }
                    )
                }
            )
        }
    }

    static func channelSearch(_ header: ChannelHeaderInfo, query: String) async throws -> (videos: [CoreVideo], playlists: [CorePlaylist]) {
        let found = try await FlowChannel.shared.search(
            channelId: header.channel.id,
            channelName: header.channel.name,
            avatarUrl: header.avatarURL?.absoluteString ?? "",
            query: query
        )
        return (found.videos.map(video(from:)), found.playlists.map(pagePlaylist(from:)))
    }

    private static func pagePlaylist(from playlist: SharedPlaylist) -> CorePlaylist {
        CorePlaylist(
            id: playlist.id,
            title: playlist.title,
            channelName: "",
            videoCount: playlist.videoCount > 0 ? Int(playlist.videoCount) : nil,
            thumbnailURL: URL(string: playlist.thumbnailUrl)
        )
    }

    private static func pageItem(from item: SharedFeedItem) -> PageItem? {
        switch item.kind {
        case "video": return item.video.map { .video(video(from: $0)) }
        case "short":
            return item.video.map {
                var short = video(from: $0)
                short.isShort = true
                return .short(short)
            }
        case "playlist": return item.playlist.map { .playlist(pagePlaylist(from: $0)) }
        case "channel":
            return item.channel.map {
                .channel(CoreChannel(
                    id: $0.id,
                    name: $0.name,
                    thumbnailURL: URL(string: $0.thumbnailUrl),
                    subscriberText: $0.subscriberCount > 0
                        ? "\(Int($0.subscriberCount).formatted(.number.notation(.compactName))) subscribers" : nil
                ))
            }
        case "post": return item.post.map { .post(channelPost(from: $0)) }
        default: return nil
        }
    }
}
