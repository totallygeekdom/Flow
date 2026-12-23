import SwiftUI
import FlowCore

/// A responsive grid of video cards. Columns adapt to the window width.
struct VideoGrid: View {
    let videos: [Video]
    var showsNotInterested = false

    @Environment(LibraryModel.self) private var library

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 16, alignment: .top)],
                  spacing: 20) {
            ForEach(videos) { video in
                NavigationLink(value: video) {
                    VideoCard(video: video)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if let channelId = video.channelId {
                        NavigationLink("Go to Channel", value: Channel(id: channelId, name: video.channelName))
                    }
                    AddToPlaylistMenu(video: video)
                    if let channelId = video.channelId {
                        Button("Block Channel") { library.blockChannel(Channel(id: channelId, name: video.channelName)) }
                    }
                    if showsNotInterested {
                        Button("Not Interested") { library.notInterested(video) }
                    }
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("https://youtu.be/\(video.id)", forType: .string)
                    }
                }
            }
        }
        .padding()
    }
}

/// One video in a grid: big thumbnail with duration, then title and channel.
struct VideoCard: View {
    let video: Video
    /// Settings > Playback. Thumbnails only by default, like Ryan's Android setup; titles are opt-in.
    @AppStorage("dearrowThumbnails") private var dearrowThumbnails = true
    @AppStorage("dearrowTitles") private var dearrowTitles = false
    @State private var branding: DeArrowBranding?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    AsyncImage(url: (dearrowThumbnails ? branding?.thumbnailURL : nil) ?? video.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                }
                .overlay(alignment: .bottom) { WatchedBar(videoId: video.id) }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) {
                    if let duration = video.formattedDuration {
                        Text(duration)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }

            Text((dearrowTitles ? branding?.title : nil) ?? video.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .task(id: video.id) {
            guard dearrowThumbnails || dearrowTitles, !video.isShort else { return }
            branding = await DeArrow.branding(for: video.id)
        }
    }

    private var subtitle: String {
        var parts = [video.channelName]
        if let views = video.viewCount { parts.append("\(views.formatted(.number.notation(.compactName))) views") }
        if let published = video.publishedAt {
            parts.append(published.formatted(.relative(presentation: .named)))
        } else if let text = video.publishedText {
            parts.append(text)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
