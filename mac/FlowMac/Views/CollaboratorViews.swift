import SwiftUI
import FlowCore

private extension Collaborator {
    var channel: Channel { Channel(id: id, name: name, thumbnailURL: avatarURL) }
}

/// The channel row of a collaboration, as on Android: the avatars stacked, both names, and one
/// button that opens the list, since a single button can't say which channel it follows.
struct CollaborationRow: View {
    let collaborators: [Collaborator]
    /// Opens the list beside the video; nil when there's no column, and it opens in a popover.
    var openList: (() -> Void)?

    @Environment(LibraryModel.self) private var library
    @State private var showsList = false

    var body: some View {
        let subscribed = collaborators.contains { library.isSubscribed($0.id) }
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    HStack(spacing: -14) {
                        ForEach(collaborators.prefix(3)) { each in
                            ChannelAvatar(channel: each.channel, size: 40)
                        }
                    }
                    Text(collaborators.map(\.name).joined(separator: " and "))
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .clickable()
            Button(subscribed ? "Subscribed" : "Subscribe", action: open)
                .buttonStyle(.bordered)
                .clickable()
                .padding(.leading, 6)
        }
        .popover(isPresented: $showsList) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Collaborators").font(.headline).padding(12)
                Divider()
                CollaboratorList(collaborators: collaborators)
            }
            .frame(width: 340)
        }
    }

    private func open() {
        if let openList { openList() } else { showsList = true }
    }
}

/// One row per channel: avatar, name and subscriber count, with its own subscribe button.
struct CollaboratorList: View {
    let collaborators: [Collaborator]

    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            ForEach(collaborators) { each in
                let channel = each.channel
                HStack(spacing: 10) {
                    Button {
                        appState.path.append(channel)
                    } label: {
                        HStack(spacing: 10) {
                            ChannelAvatar(channel: channel, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(each.name).lineLimit(1)
                                if let subscribers = each.subscriberText {
                                    Text(subscribers).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    .disabled(each.id.isEmpty)
                    if !each.id.isEmpty { SubscribeButton(channel: channel) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }
}
