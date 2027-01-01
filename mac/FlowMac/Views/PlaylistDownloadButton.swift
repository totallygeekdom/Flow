import FlowCore
import SwiftUI

/// The Download button of a playlist: asks for one quality for all of it, and later offers the
/// videos added since.
struct PlaylistDownloadButton: View {
    let id: String
    let title: String
    let videos: [Video]
    /// The whole list, for a playlist whose later pages aren't loaded yet.
    var allVideos: (() async throws -> [Video])?
    /// Icons with tooltips, for a playlist page's row of icon buttons.
    var iconOnly = false

    @Environment(DownloadManager.self) private var downloads
    @AppStorage("downloadAskEveryTime", store: .standard) private var askEveryTime = true
    @AppStorage("defaultDownloadQuality", store: .standard) private var defaultQuality = "720p"
    @AppStorage("lastBatchDownloadQuality", store: .standard) private var lastQuality = "SAME_AS_DOWNLOADS"
    @State private var choosing: [Video]?
    @State private var removing = false
    @State private var loading = false

    private var qualities: [DownloadBatchQuality] {
        let all = DownloadBatchQuality.allCases
        return all.filter { $0.rawValue == lastQuality } + all.filter { $0.rawValue != lastQuality }
    }

    var body: some View {
        HStack(spacing: 10) {
            if downloads.collection(id) == nil {
                Button(loading ? "Loading…" : "Download", systemImage: "arrow.down.circle") { start(videos, whole: true) }
                    .disabled(videos.isEmpty || loading)
                    .modifier(RoundInHeader(isRound: iconOnly))
                    .tooltip("Save this playlist to watch offline")
                    .clickable()
            } else {
                let fresh = downloads.newVideos(in: id, from: videos)
                if !fresh.isEmpty {
                    Button("Download \(fresh.count) New", systemImage: "arrow.down.circle") { start(fresh, whole: false) }
                        .modifier(RoundInHeader(isRound: iconOnly))
                        .tooltip("Download \(fresh.count) new videos")
                        .clickable()
                }
                Button("Remove Downloads…", systemImage: "checkmark.circle") { removing = true }
                    .modifier(RoundInHeader(isRound: iconOnly))
                    .tooltip("Remove this playlist's downloads")
                    .clickable()
            }
        }
        .labelStyle(PlaylistDownloadLabelStyle(iconOnly: iconOnly))
        .confirmationDialog(
            "Download \(choosing?.count ?? 0) videos",
            isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })
        ) {
            // The last quality used comes first, so Return picks it.
            ForEach(qualities) { quality in
                Button(quality.label(yourQuality: defaultQuality)) {
                    lastQuality = quality.rawValue
                    if let choosing { downloads.downloadPlaylist(id: id, title: title, videos: choosing, quality: quality) }
                }
            }
        }
        .confirmationDialog("Remove \(title)?", isPresented: $removing) {
            Button("Delete Downloads", role: .destructive) { downloads.removeCollection(id) }
            Button("Keep Files") { downloads.removeCollection(id, deleteFiles: false) }
        } message: {
            Text("Its downloads are deleted too, unless another downloaded playlist holds them.")
        }
    }

    private func start(_ shown: [Video], whole: Bool) {
        Task {
            var list = shown
            if whole, let allVideos {
                loading = true
                list = (try? await allVideos()) ?? shown
                loading = false
            }
            if askEveryTime {
                choosing = list
            } else {
                let quality = downloads.collection(id).flatMap { DownloadBatchQuality(rawValue: $0.quality) } ?? .SAME_AS_DOWNLOADS
                downloads.downloadPlaylist(id: id, title: title, videos: list, quality: quality)
            }
        }
    }
}

private struct PlaylistDownloadLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            if iconOnly {
                configuration.icon.roundIconLabel()
            } else {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// On a playlist page the icon sits in a round glass button like the others beside it.
private struct RoundInHeader: ViewModifier {
    let isRound: Bool

    func body(content: Content) -> some View {
        if isRound {
            content.roundGlass()
        } else {
            content
        }
    }
}
