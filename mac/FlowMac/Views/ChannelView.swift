import SwiftUI
import FlowCore

/// A channel's page: its name, a Subscribe button and its latest uploads.
struct ChannelView: View {
    let channel: Channel

    @State private var name: String?
    @State private var videos: [Video] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var resolved: Channel {
        var channel = channel
        channel.name = name ?? channel.name
        return channel
    }

    var body: some View {
        ScrollView {
            HStack(spacing: 16) {
                ChannelAvatar(channel: resolved, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(resolved.name).font(.title.bold())
                    Text(resolved.subscriberText ?? "Latest uploads").foregroundStyle(.secondary)
                }
                Spacer()
                SubscribeButton(channel: resolved)
            }
            .padding([.horizontal, .top])

            if isLoading {
                ProgressView().padding(40)
            } else if let errorMessage {
                ContentUnavailableView("Couldn't Load Channel", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
            } else {
                VideoGrid(videos: videos)
            }
        }
        .navigationTitle(resolved.name)
        .task(id: channel.id) {
            do {
                let feed = try await InnerTube.shared.channelFeed(channelId: channel.id)
                name = feed.name.isEmpty ? nil : feed.name
                videos = feed.videos
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
