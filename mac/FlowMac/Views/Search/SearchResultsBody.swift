import SwiftUI
import FlowCore

/// A finished search: the spelling note, then results in the same columns as Home, with channel
/// cards and strips across the whole width. Shorts on their own are a grid of tall cards.
struct SearchResultsBody: View {
    let isListMode: Bool
    let search: (String) -> Void

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @State private var width: CGFloat = 0

    private var model: SearchModel { appState.search }

    /// What's left once channels you've blocked since searching are gone.
    private var items: [SearchItem] {
        model.items.filter { item in
            switch item {
            case .video(let video): !library.data.isBlocked(video.channelId)
            case .channel(let result): !library.data.isBlocked(result.channel.id)
            case .playlist, .strip: true
            }
        }
    }

    var body: some View {
        if model.isLoading && items.isEmpty {
            ProgressView("Searching…")
        } else if let message = model.errorMessage {
            LoadFailed(title: "Search Failed", message: message) { model.retry(library: library) }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let correction = model.correction, !model.exactQuery {
                        correctionRow(correction)
                    }
                    if model.musicFallback {
                        Text("YouTube asks to sign in for this search. Showing results from YouTube Music.")
                            .foregroundStyle(.secondary)
                    }
                    if items.isEmpty && model.continuation == nil {
                        ContentUnavailableView(emptyTitle, systemImage: "magnifyingglass")
                    } else if model.filter.type == .shorts {
                        shortsGrid
                    } else {
                        results
                    }
                    footer
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            // A new search starts at the top.
            .id("\(model.query)|\(model.filter)|\(model.exactQuery)")
        }
    }

    private var emptyTitle: String {
        switch model.filter.type.hasVideoFilters ? model.filter.watched : .any {
        case .any: "No results found"
        case .watched: "No watched videos here"
        case .unwatched: "No unwatched videos here"
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.nextPageFailed {
            Button("Couldn't load more. Try Again") { Task { await model.loadMore() } }
                .capsuleButton()
                .frame(maxWidth: .infinity)
                .clickable()
        } else if let token = model.continuation {
            // `.id` gives each page's spinner a fresh task.
            LoadMoreRow { await model.loadMore() }.id(token)
        }
    }

    private func correctionRow(_ correction: SearchSpelling) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if correction.showingResultsFor {
                Text("Showing results for \(Text(correction.styled))").foregroundStyle(.secondary)
                if let original = correction.originalQuery {
                    Button("Search instead for \(original)") {
                        appState.searchText = original
                        model.searchExactly(original, library: library)
                    }
                    .buttonStyle(.link)
                    .clickable()
                }
            } else {
                Button { search(correction.correctedQuery) } label: {
                    Text("Did you mean \(Text(correction.styled))")
                }
                .buttonStyle(.link)
                .clickable()
            }
        }
    }

    // MARK: Results

    /// Runs of videos and playlists share a grid; anything wide breaks the run.
    private var blocks: [[SearchItem]] {
        items.reduce(into: []) { blocks, item in
            if !item.takesWholeRow, let last = blocks.last?.last, !last.takesWholeRow {
                blocks[blocks.count - 1].append(item)
            } else {
                blocks.append([item])
            }
        }
    }

    private var columns: [GridItem] {
        let count = isListMode ? 1 : (FeedColumns(rawValue: feedColumns) ?? .auto).count(width: width)
        return Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: max(count, 1))
    }

    private var results: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(blocks, id: \.first?.id) { block in
                switch block.first {
                case .channel(let result):
                    SearchChannelCard(result: result)
                case .strip(let strip):
                    SearchStripView(strip: strip, isWide: width >= 600)
                default:
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(block) { item in
                            switch item {
                            case .video(let video):
                                VideoGridCell(video: video, asRow: isListMode)
                            case .playlist(let playlist):
                                NavigationLink(value: playlist) {
                                    PlaylistCard(playlist: playlist, fillsWidth: !isListMode)
                                }
                                .buttonStyle(.plain)
                            case .channel, .strip:
                                EmptyView()
                            }
                        }
                    }
                }
            }
        }
    }

    private var shortsGrid: some View {
        let shorts = items.compactMap { item -> Video? in
            guard case .video(let video) = item else { return nil }
            return video
        }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14, alignment: .top)],
                         spacing: 18) {
            ForEach(Array(shorts.enumerated()), id: \.element.id) { index, short in
                NavigationLink(value: ShortsSelection(shorts: shorts, index: index)) {
                    ShortCard(video: short)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The creator above the results: picture, handle and counts, Subscribe, and their latest uploads.
private struct SearchChannelCard: View {
    let result: SearchChannelResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                NavigationLink(value: result.channel) {
                    HStack(spacing: 14) {
                        ChannelAvatar(channel: result.channel, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(result.channel.name).font(.title3.weight(.semibold)).lineLimit(1)
                                if result.isVerified {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .hoverHelp("Verified")
                                        .accessibilityLabel("Verified")
                                }
                            }
                            if !details.isEmpty {
                                Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                    .clickable()
                }
                .buttonStyle(.plain)
                SubscribeButton(channel: result.channel)
                NavigationLink(value: result.channel) { Text("Go to channel").pillLabel() }
                    .glassPill()
                    .clickable()
            }
            if !result.latest.isEmpty {
                if let title = result.latestTitle {
                    NavigationLink(value: result.channel) {
                        Label(title, systemImage: "chevron.right")
                            .labelStyle(TrailingIconLabelStyle())
                            .font(.headline)
                            .clickable()
                    }
                    .buttonStyle(.plain)
                }
                VideoStripRow(videos: result.latest)
            }
        }
        .padding(14)
        .panelSurface()
    }

    private var details: String {
        var parts = [result.handle, result.channel.subscriberText ?? ""]
        if result.videoCount > 0 { parts.append("\(result.videoCount) videos") }
        return parts.filter { !$0.isEmpty }.joined(separator: " • ")
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.caption)
        }
    }
}

/// Videos side by side, scrolled sideways.
private struct VideoStripRow: View {
    let videos: [Video]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(videos) { video in
                    VideoGridCell(video: video).frame(width: 260)
                }
            }
        }
        // A lazy sideways row has no height of its own, so it can stretch down the page.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A strip between results, fenced by dividers: Shorts, a few videos with "Show more", or posts.
private struct SearchStripView: View {
    let strip: SearchStrip
    /// A wide window shows a videos strip as rows, so one card doesn't fill the screen.
    let isWide: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = strip.kind == .shorts ? "Shorts" : strip.title {
                Text(title).font(.title3.weight(.semibold))
            }
            switch strip.kind {
            case .shorts: shorts
            case .videos: videos
            case .posts: posts
            }
        }
        .padding(.vertical, 8)
    }

    private var shorts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(strip.videos.enumerated()), id: \.element.id) { index, short in
                    NavigationLink(value: ShortsSelection(shorts: strip.videos, index: index)) {
                        ShortCard(video: short)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .pageRow()
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var videos: some View {
        let collapsed = strip.collapsedCount ?? strip.videos.count
        ForEach(expanded ? strip.videos : Array(strip.videos.prefix(collapsed))) { video in
            VideoGridCell(video: video, asRow: isWide)
        }
        if strip.videos.count > collapsed {
            Button(expanded ? "Show less" : "Show more", systemImage: expanded ? "chevron.up" : "chevron.down") {
                expanded.toggle()
            }
            .frame(maxWidth: .infinity)
            .clickable()
        }
    }

    private var posts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(strip.posts) { post in
                    PostCard(post: post, compact: true).frame(width: 340)
                }
            }
        }
        .pageRow()
        .fixedSize(horizontal: false, vertical: true)
    }
}
