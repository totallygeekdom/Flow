import FlowCore
import SwiftUI

/// The video menu's pages for a collaboration: its channels, or which of them to hide.
struct CollaboratorSheet: View {
    let request: CollaboratorRequest

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var channels: [Collaborator]?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(request.hides ? "Don't show which channel?" : "Collaborators").font(.title3.bold())
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
            Divider()
            if let channels {
                ScrollView {
                    if request.hides {
                        hideRows(channels)
                    } else {
                        CollaboratorList(collaborators: channels)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 380, height: 320)
        // Opening a channel closes the sheet.
        .onChange(of: appState.path) { dismiss() }
        .onChange(of: appState.videoKey) { dismiss() }
        .task {
            let found = await SharedEngine.collaborators(videoId: request.video.id).filter { !$0.id.isEmpty }
            // A byline that only looked like one: the video's own channel.
            channels = found.count > 1 ? found : [Collaborator(
                id: request.video.channelId ?? "", name: request.video.channelName,
                avatarURL: request.video.channelThumbnailURL, subscriberText: nil)]
        }
    }

    private func hideRows(_ channels: [Collaborator]) -> some View {
        VStack(spacing: 0) {
            ForEach(channels) { each in
                Button {
                    library.menuBlockChannel(Channel(id: each.id, name: each.name, thumbnailURL: each.avatarURL))
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        ChannelAvatar(channel: Channel(id: each.id, name: each.name, thumbnailURL: each.avatarURL), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(each.name)
                            if let subscribers = each.subscriberText {
                                Text(subscribers).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "nosign").foregroundStyle(.red)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .clickable()
                .hoverHelp("Don't show \(each.name)")
            }
        }
    }
}
