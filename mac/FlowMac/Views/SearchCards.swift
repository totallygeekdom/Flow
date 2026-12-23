import SwiftUI
import FlowCore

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

/// A tall 9:16 card for a Short.
struct ShortCard: View {
    let video: Video
    /// Title only, as on Android: DeArrow's frames are landscape and this picture is portrait.
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @State private var deArrowTitle: (id: String, title: String?)?

    private var title: String {
        (dearrowEnabled && deArrowTitle?.id == video.id ? deArrowTitle?.title : nil) ?? video.title
    }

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
            Text(title)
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
        .task(id: "\(video.id) \(dearrowEnabled)") {
            guard dearrowEnabled, !LocalMedia.isLocal(video.id) else { return }
            deArrowTitle = (video.id, await SharedExtras.deArrowTitle(videoId: video.id))
        }
    }
}

/// A playlist card: thumbnail with a video count badge, then title and owner.
struct PlaylistCard: View {
    let playlist: Playlist
    /// Takes its column's width instead of its own.
    var fillsWidth = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(width: fillsWidth ? nil : 240)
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
                .frame(maxWidth: fillsWidth ? .infinity : 240, alignment: .leading)
            if !playlist.channelName.isEmpty {
                Text(playlist.channelName).font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .clickable()
    }
}
