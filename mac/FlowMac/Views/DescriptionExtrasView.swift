import FlowCore
import SwiftUI

/// What an open description lists besides its text, as on Android: cards for the videos it links,
/// the songs used, and "How this was made".
struct DescriptionExtrasView: View {
    let extras: DescriptionExtras

    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller

    var body: some View {
        if extras != DescriptionExtras() {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(extras.videos, id: \.self) { linked in
                    card(picture: URL(string: "https://i.ytimg.com/vi/\(linked.videoId)/mqdefault.jpg"),
                         title: linked.title, lines: []) {
                        open(linked.videoId, title: linked.title, at: linked.start)
                    }
                }
                if !extras.songs.isEmpty {
                    Text(extras.songsTitle.isEmpty ? "Music" : extras.songsTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(extras.songs, id: \.self) { song in
                        card(picture: song.thumbnailURL, square: true, title: song.title,
                             lines: [song.artist, song.album].filter { !$0.isEmpty },
                             action: song.videoId.isEmpty ? nil : { open(song.videoId, title: song.title, at: 0) })
                    }
                }
                if !extras.disclosureText.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(extras.disclosureTitle.isEmpty ? "How this was made" : extras.disclosureTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(extras.disclosureText).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(picture: URL?, square: Bool = false, title: String, lines: [String],
                      action: (() -> Void)?) -> some View {
        let row = HStack(spacing: 10) {
            AsyncImage(url: picture) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
                .frame(width: square ? 48 : 85, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(2)
                ForEach(lines, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        if let action {
            Button(action: action) { row }
                .buttonStyle(.plain)
                .clickable()
        } else {
            row
        }
    }

    private func open(_ videoId: String, title: String, at start: Double) {
        if start > 0 { controller.start(videoId, at: start) }
        appState.open(Video(id: videoId, title: title, channelName: ""))
    }
}
