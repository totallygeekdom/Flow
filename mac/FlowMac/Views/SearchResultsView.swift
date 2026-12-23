import SwiftUI
import FlowCore

/// Search results grouped like YouTube: channels, then Shorts and
/// playlists in horizontal shelves, then videos.
struct SearchResultsView: View {
    let results: SearchResults
    /// Loads the next page; called when you scroll to the end.
    var loadMore: (() async -> Void)?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if !results.channels.isEmpty {
                    section("Channels") {
                        ForEach(results.channels) { channel in
                            ChannelRow(channel: channel)
                        }
                    }
                }
                if !results.shorts.isEmpty {
                    shelf("Shorts") {
                        ForEach(Array(results.shorts.enumerated()), id: \.element.id) { index, short in
                            NavigationLink(value: ShortsSelection(shorts: results.shorts, index: index)) {
                                ShortCard(video: short)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !results.playlists.isEmpty {
                    shelf("Playlists") {
                        ForEach(results.playlists) { playlist in
                            NavigationLink(value: playlist) { PlaylistCard(playlist: playlist) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                if !results.videos.isEmpty {
                    section("Videos") {
                        ForEach(results.videos) { video in
                            NavigationLink(value: video) { VideoRow(video: video) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    QueueMenuItems(video: video)
                                    AddToPlaylistMenu(video: video)
                                }
                        }
                    }
                }
                if results.continuation != nil, let loadMore {
                    // `.id` gives each page's spinner a fresh task.
                    LoadMoreRow(load: loadMore).id(results.continuation)
                }
            }
            .padding(.vertical)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold())
            content()
        }
        .padding(.horizontal)
    }

    private func shelf(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) { content() }
                    .padding(.horizontal)
            }
            // A lazy sideways row has no height of its own, so it can stretch down the page.
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A round channel picture, or the first letter of its name if there's no picture.
struct ChannelAvatar: View {
    let channel: Channel
    var size: CGFloat = 40

    var body: some View {
        AsyncImage(url: channel.thumbnailURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Text(String(channel.name.prefix(1)).uppercased())
                .font(.system(size: size * 0.45, weight: .bold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // Small pictures have no room for a label.
        .overlay(alignment: .topTrailing) {
            if size >= 36 { ChannelGroupBadge(channelId: channel.id) }
        }
    }
}

struct ChannelRow: View {
    let channel: Channel

    var body: some View {
        HStack(spacing: 14) {
            NavigationLink(value: channel) {
                HStack(spacing: 14) {
                    ChannelAvatar(channel: channel, size: 72)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.name).font(.headline)
                        if let subscribers = channel.subscriberText {
                            Text(subscribers).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .clickable()
            }
            .buttonStyle(.plain)
            SubscribeButton(channel: channel)
        }
    }
}

/// A tall 9:16 card for a Short.
struct ShortCard: View {
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .frame(width: 150, height: 266)
                .overlay {
                    AsyncImage(url: video.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(video.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .frame(width: 150, alignment: .leading)
            if let views = video.viewCount {
                Text("\(views.formatted(.number.notation(.compactName))) views")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .clickable()
    }
}

/// A playlist card: thumbnail with a video count badge, then title and owner.
struct PlaylistCard: View {
    let playlist: Playlist

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .frame(width: 240, height: 135)
                .overlay {
                    AsyncImage(url: playlist.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) {
                    Label(playlist.videoCount.map { "\($0) videos" } ?? "Playlist", systemImage: "list.bullet")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            Text(playlist.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .frame(width: 240, alignment: .leading)
            if !playlist.channelName.isEmpty {
                Text(playlist.channelName).font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .clickable()
    }
}
