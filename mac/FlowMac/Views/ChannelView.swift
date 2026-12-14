import SwiftUI
import FlowCore

/// A channel's page: avatar, name, subscribers and Subscribe, then
/// Videos, Shorts and Playlists tabs, like Flow on Android.
struct ChannelView: View {
    let channel: Channel

    @State private var tab: ChannelTab = .videos
    @State private var header: Channel?
    @State private var pages: [ChannelTab: ChannelPage] = [:]
    @State private var isLoading = false
    @State private var errorMessage: String?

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
                SubscribeButton(channel: resolved)
            }
            .padding([.horizontal, .top])

            Picker("Tab", selection: $tab) {
                ForEach(ChannelTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            .padding(.top, 8)

            content
        }
        .navigationTitle(resolved.name)
        .task(id: tab) { await load(tab) }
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
        } else if let errorMessage {
            ContentUnavailableView("Couldn't Load Channel", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
        } else {
            ProgressView().padding(40)
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).padding(40)
    }

    /// Loads a tab the first time it's shown, then keeps it.
    private func load(_ tab: ChannelTab) async {
        guard pages[tab] == nil else { return }
        errorMessage = nil
        do {
            let page = try await InnerTube.shared.channel(id: channel.id, tab: tab)
            pages[tab] = page
            if header == nil || header?.thumbnailURL == nil { header = page.channel }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
