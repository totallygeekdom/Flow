import FlowCore
import SwiftUI

/// Android's Details page of the video menu: facts as rows, each copying its value when clicked.
struct VideoDetailsSheet: View {
    let video: Video
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryModel.self) private var library
    @State private var info: PlayerInfo?
    @State private var next: WatchNext?
    @State private var votes: VoteCounts?
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Details").font(.title2.bold())
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
            Form {
                ForEach(lines, id: \.label) { line in
                    Button {
                        if line.value.hasPrefix("http") {
                            library.copyLink(line.value)
                        } else {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(line.value, forType: .string)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.value)
                                Text(line.label).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    .hoverHelp("Copy \(line.label.lowercased())")
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 440, height: 520)
        .task {
            async let player = try? SharedEngine.player(videoId: video.id)
            async let page = try? SharedEngine.watchNext(videoId: video.id)
            async let counted = SharedExtras.votes(videoId: video.id)
            info = await player
            next = await page
            // Settings > Return YouTube Dislike, as everywhere else dislikes show.
            if UserDefaults.standard.object(forKey: "returnYouTubeDislike") as? Bool ?? true {
                votes = await counted
            }
            isLoading = false
        }
    }

    private var lines: [(label: String, value: String)] {
        let loaded = info?.video
        // As on Android, the sound stream YouTube rates highest.
        let sound = info?.adaptiveFormats.filter(\.isAudio).max { $0.bitrate < $1.bitrate }
        let likes = next?.likeCount ?? votes?.likes
        let all: [(String, String?)] = [
            ("Title", video.title.isEmpty ? loaded?.title : video.title),
            ("Artist", loaded?.channelName ?? video.channelName),
            ("Views", (loaded?.viewCount ?? video.viewCount).map { $0.formatted() }),
            ("Likes", likes.flatMap { $0 > 0 ? $0.formatted() : nil }),
            ("Dislikes", votes.map { $0.dislikes.formatted() }),
            ("Subscribers", next?.subscriberText),
            ("Duration", (loaded?.duration ?? video.duration).flatMap { Video.format(seconds: $0) }),
            ("Data use by quality", info?.dataUse
                .map { "\($0.height)p  \(ByteCountFormatter.string(fromByteCount: $0.bytes, countStyle: .file))" }
                .joined(separator: "\n")),
            ("Uploaded", (loaded?.publishedAt ?? video.publishedAt)?.formatted(date: .abbreviated, time: .omitted)
                ?? video.publishedText),
            ("Video ID", video.id),
            ("Channel ID", loaded?.channelId ?? video.channelId),
            ("Quality", sound?.qualityLabel),
            ("iTag", sound.map { String($0.itag) }),
            ("Mime Type", sound?.mimeType),
            ("Bitrate", sound.map { "\(($0.bitrate / 1000).formatted()) kbps" }),
            ("Sample rate", sound?.sampleRate.map { "\($0.formatted()) Hz" }),
            ("File size", sound?.contentLength.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }),
        ]
        return all.compactMap { label, value in
            guard let value, !value.isEmpty else { return nil }
            return (label, value)
        }
    }
}
