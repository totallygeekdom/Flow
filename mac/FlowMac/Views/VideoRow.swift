import SwiftUI
import FlowCore

/// One video in a list: thumbnail with duration, title, channel and views.
struct VideoRow: View {
    @Environment(LibraryModel.self) private var library
    let video: Video
    var badge: String?
    var showsDate = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: video.thumbnailURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 168, height: 94)
            .overlay(alignment: .bottom) { WatchedBar(videoId: video.id) }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomTrailing) {
                if let duration = badge ?? video.formattedDuration {
                    Text(duration)
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 4)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.white)
                        .padding(4)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                VideoTitle(videoId: video.id, fallback: video.title)
                    .font(.headline)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    VideoChannelAvatar(video: video, size: 20)
                    Text(video.channelName)
                        .foregroundStyle(.secondary)
                }
                if library.aiList.warns(video.channelId) {
                    Text("Suspected AI").font(.caption).foregroundStyle(.tertiary)
                }
                if !details.isEmpty {
                    Text(details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .clickable()
    }

    private var details: String {
        var parts: [String] = []
        if let views = video.viewCount { parts.append("\(views.formatted(.number.notation(.compactName))) views") }
        if showsDate, let published = video.dateText(.lists) { parts.append(published) }
        return parts.joined(separator: " · ")
    }
}
