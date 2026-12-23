import SwiftUI
import FlowCore

/// Remembers each channel's round picture for this run of the app. Some lists (search, Home)
/// give the picture with each video; others (related videos, Shorts) don't, so when a video
/// has none we look it up once per channel from your subscriptions or the channel's page.
@MainActor @Observable
final class ChannelAvatarStore {
    static let shared = ChannelAvatarStore()

    private var urls: [String: URL] = [:]
    private var loading: Set<String> = []
    private var failed: Set<String> = []

    func url(for channelId: String) -> URL? { urls[channelId] }

    func remember(_ url: URL?, for channelId: String) {
        if let url { urls[channelId] = url }
    }

    func load(channelId: String, name: String, subscriptions: [Channel]) async {
        guard urls[channelId] == nil, !loading.contains(channelId), !failed.contains(channelId) else { return }
        if let known = subscriptions.first(where: { $0.id == channelId })?.thumbnailURL {
            urls[channelId] = known
            return
        }
        loading.insert(channelId)
        defer { loading.remove(channelId) }
        do {
            let page = try await SharedEngine.channel(id: channelId, tab: .videos, knownName: name)
            if let url = page.channel.thumbnailURL { urls[channelId] = url } else { failed.insert(channelId) }
        } catch {
            failed.insert(channelId)
        }
    }
}

/// The channel's round picture beside a video's channel name, like Android Flow's cards.
/// Shows the channel's first letter until the picture is known (or if it never is).
/// With `opensChannel` on, clicking it goes to the channel's page.
struct VideoChannelAvatar: View {
    let video: Video
    var size: CGFloat = 36
    var opensChannel = true

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    private var store: ChannelAvatarStore { .shared }

    private var channel: Channel? {
        guard let id = video.channelId else { return nil }
        var channel = Channel(id: id, name: video.channelName)
        channel.thumbnailURL = video.channelThumbnailURL ?? store.url(for: id)
        return channel
    }

    var body: some View {
        if let channel {
            let avatar = ChannelAvatar(channel: channel, size: size)
                .task(id: channel.id) {
                    if let url = video.channelThumbnailURL {
                        store.remember(url, for: channel.id)
                    } else {
                        await store.load(channelId: channel.id, name: video.channelName, subscriptions: library.data.subscriptions)
                    }
                }
            if opensChannel {
                Button { appState.path.append(channel) } label: { avatar }
                    .buttonStyle(.plain)
                    .clickable()
                    .tooltip(video.channelName)
            } else {
                avatar
            }
        }
    }
}
