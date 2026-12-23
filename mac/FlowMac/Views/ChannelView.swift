import SwiftUI
import FlowCore

/// A channel's page: avatar, name, subscribers and Subscribe, then
/// Videos, Shorts and Playlists tabs, like Flow on Android.
struct ChannelView: View {
    let channel: Channel
    @Environment(LibraryModel.self) private var library

    @State private var tab: ChannelTab = .videos
    @State private var header: Channel?
    @State private var pages: [ChannelTab: ChannelPage] = [:]
    @State private var isLoading = false
    /// Kept per tab, so one tab's failure doesn't show under another.
    @State private var errors: [ChannelTab: String] = [:]

    private var resolved: Channel {
        var shown = header ?? channel
        if shown.name.isEmpty { shown.name = channel.name }
        shown.thumbnailURL = shown.thumbnailURL ?? channel.thumbnailURL
        shown.subscriberText = shown.subscriberText ?? channel.subscriberText
        return shown
    }

    var body: some View {
        ScrollView {
            HStack(spacing: 16) {
                ChannelAvatar(channel: resolved, size: 80)
                VStack(alignment: .leading, spacing: 4) {
                    Text(resolved.name).font(.title.bold())
                    if let subscribers = resolved.subscriberText {
                        Text(subscribers).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let link = URL(string: "https://www.youtube.com/channel/\(channel.id)") {
                    ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }
                        .tooltip("Share")
                        .clickable()
                }
                SubscribeButton(channel: resolved)
            }
            .padding([.horizontal, .top])

            ChannelNoteCard(channel: resolved)

            HStack {
                Picker("Tab", selection: $tab) {
                    ForEach(ChannelTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)
                // Community posts are their own page; only Android's code reads them.
                NavigationLink(value: ChannelPosts(channel: resolved)) {
                    Label("Posts", systemImage: "text.bubble")
                }
            }
            .padding(.top, 8)

            content

            if let token = pages[tab]?.continuation {
                LoadMoreRow { await loadMore(tab, token: token) }.id(token)
            }
        }
        .navigationTitle(resolved.name)
        .task(id: tab) { await load(tab) }
        // Clears the channel's new-upload mark in Subscriptions.
        .task { library.subscriptions.channelOpened(channel.id) }
    }

    @ViewBuilder
    private var content: some View {
        if let page = pages[tab] {
            switch tab {
            case .videos:
                if page.videos.isEmpty { empty("No videos") } else { VideoGrid(videos: page.videos) }
            case .shorts:
                if page.shorts.isEmpty {
                    empty("No Shorts")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14, alignment: .top)],
                              spacing: 18) {
                        ForEach(Array(page.shorts.enumerated()), id: \.element.id) { index, short in
                            NavigationLink(value: ShortsSelection(shorts: page.shorts, index: index)) {
                                ShortCard(video: short)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            case .playlists:
                if page.playlists.isEmpty {
                    empty("No playlists")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 280), spacing: 16, alignment: .top)],
                              spacing: 20) {
                        ForEach(page.playlists) { playlist in
                            NavigationLink(value: playlist) { PlaylistCard(playlist: playlist) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
        } else if let message = errors[tab] {
            let failed = tab
            LoadFailed(title: "Couldn't Load Channel", message: message) {
                errors[failed] = nil
                Task { await load(failed) }
            }
        } else {
            ProgressView().padding(40)
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).padding(40)
    }

    /// Adds the next page of a tab as you reach the bottom.
    private func loadMore(_ tab: ChannelTab, token: String) async {
        guard var page = pages[tab] else { return }
        guard let more = try? await SharedEngine.channelMore(resolved, tab: tab, token: token) else {
            page.continuation = nil
            pages[tab] = page
            return
        }
        let knownVideos = Set(page.videos.map(\.id))
        let knownShorts = Set(page.shorts.map(\.id))
        let knownPlaylists = Set(page.playlists.map(\.id))
        page.videos += more.videos.filter { !knownVideos.contains($0.id) }
        page.shorts += more.shorts.filter { !knownShorts.contains($0.id) }
        page.playlists += more.playlists.filter { !knownPlaylists.contains($0.id) }
        page.continuation = more.continuation
        pages[tab] = page
    }

    /// Loads a tab the first time it's shown, then keeps it.
    private func load(_ tab: ChannelTab) async {
        guard pages[tab] == nil else { return }
        errors[tab] = nil
        do {
            let page = try await SharedEngine.channel(id: channel.id, tab: tab, knownName: channel.name)
            pages[tab] = page
            if header == nil || header?.thumbnailURL == nil { header = page.channel }
        } catch is CancellationError {
        } catch {
            if Task.isCancelled { return }
            errors[tab] = error.localizedDescription
        }
    }
}
