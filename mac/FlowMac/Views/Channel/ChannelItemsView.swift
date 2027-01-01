import SwiftUI
import FlowCore

/// A tab's videos, Shorts, playlists and channels, as a grid or a list.
struct ChannelItemsGrid: View {
    let items: [PageItem]
    let isGrid: Bool
    let isShorts: Bool

    var body: some View {
        if isShorts {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14, alignment: .top)],
                      spacing: 18) {
                ForEach(items) { cell($0) }
            }
            .padding()
        } else if isGrid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 16, alignment: .top)],
                      spacing: 20) {
                ForEach(items) { cell($0) }
            }
            .padding()
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(items) { cell($0) }
            }
            .padding()
        }
    }

    private var shorts: [Video] {
        items.compactMap { item -> Video? in if case .short(let video) = item { video } else { nil } }
    }

    private func cell(_ item: PageItem) -> some View {
        ChannelItemCell(item: item, asRow: !isGrid && !isShorts, shorts: shorts)
    }
}

/// One thing a channel lists.
struct ChannelItemCell: View {
    let item: PageItem
    let asRow: Bool
    /// The Shorts around this one, so the player can swipe on through them.
    let shorts: [Video]

    var body: some View {
        switch item {
        case .video(let video):
            VideoGridCell(video: video, asRow: asRow)
        case .short(let video):
            NavigationLink(value: ShortsSelection(shorts: shorts, index: shorts.firstIndex { $0.id == video.id } ?? 0)) {
                ShortCard(video: video)
            }
            .buttonStyle(.plain)
        case .playlist(let playlist):
            NavigationLink(value: playlist) { PlaylistCard(playlist: playlist, fillsWidth: !asRow) }
                .buttonStyle(.plain)
        case .channel(let channel):
            NavigationLink(value: channel) {
                HStack(spacing: 12) {
                    ChannelAvatar(channel: channel, size: 48)
                    VStack(alignment: .leading) {
                        Text(channel.name).fontWeight(.semibold)
                        if let subscribers = channel.subscriberText {
                            Text(subscribers).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .clickable()
            }
            .buttonStyle(.plain)
        case .post(let post):
            PostCard(post: post, compact: !asRow)
        }
    }
}

/// The Home tab: the channel's own shelves. An arrow opens the whole shelf where Android's does.
struct ChannelHomeShelves: View {
    let shelves: [PageShelf]
    let shortsEnabled: Bool
    let openTab: (Int) -> Void

    @State private var expanded: Set<String> = []

    var body: some View {
        if shelves.isEmpty {
            ContentUnavailableView("Nothing here yet.", systemImage: "rectangle.stack")
        } else {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(shelves) { shelf in
                    let items = shelf.items.filter { item in
                        if case .short = item { shortsEnabled } else { true }
                    }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            title(shelf)
                            row(shelf, items: items)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func title(_ shelf: PageShelf) -> some View {
        if let playlistId = shelf.morePlaylistId {
            NavigationLink(value: Playlist(id: playlistId, title: shelf.title)) {
                ShelfHeading { titleText(shelf) }
            }
            .buttonStyle(.plain)
            .tooltip("Show all")
            .clickable()
        } else if let tab = shelf.moreTab {
            Button { openTab(tab) } label: {
                ShelfHeading { titleText(shelf) }
            }
            .buttonStyle(.plain)
            .tooltip("Show all")
            .clickable()
        } else {
            titleText(shelf).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func titleText(_ shelf: PageShelf) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !shelf.title.isEmpty { Text(shelf.title).font(.title3.bold()) }
            if !shelf.subtitle.isEmpty { Text(shelf.subtitle).font(.caption).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private func row(_ shelf: PageShelf, items: [PageItem]) -> some View {
        let shorts = items.compactMap { item -> Video? in if case .short(let video) = item { video } else { nil } }
        if shelf.isList {
            let limit = expanded.contains(shelf.id) ? items.count : (shelf.collapsedCount ?? items.count)
            ForEach(items.prefix(limit)) { ChannelItemCell(item: $0, asRow: true, shorts: shorts) }
            if items.count > limit {
                Button("Show more") { expanded.insert(shelf.id) }.capsuleButton()
            }
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(items) { item in
                        ChannelItemCell(item: item, asRow: false, shorts: shorts)
                            .frame(width: width(of: item))
                    }
                }
            }
            .pageRow()
        }
    }

    private func width(of item: PageItem) -> CGFloat {
        switch item {
        case .short: 150
        case .post: 320
        default: 260
        }
    }
}
