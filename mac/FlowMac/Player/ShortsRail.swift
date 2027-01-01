import SwiftUI
import FlowCore

/// The buttons beside a Short: Like, Comments, Save, Share and More, as on Android.
struct ShortsRail: View {
    let short: Video
    let info: ShortInfo?
    let showComments: () -> Void
    let showDescription: () -> Void
    /// Only in the Shorts feed, which can change course.
    var wantMore: (() -> Void)?
    let notInterested: () -> Void
    let block: () -> Void

    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var controller
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("shortsPlaybackMode") private var mode = ShortsPlaybackMode.loop.rawValue
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false

    private var link: URL { URL(string: "https://youtube.com/shorts/\(short.id)")! }

    var body: some View {
        let liked = library.data.isLiked(short.id)
        let saved = library.data.isSavedShort(short.id)
        // Liking or saving before the title has arrived would store an empty one.
        let unnamed = short.title.isEmpty

        ShortsRailButton(liked ? "Unlike" : "Like", systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                         caption: info?.likeCount.map(compact) ?? "Like") {
            library.toggleLike(short, learns: false)
        }
        .disabled(unnamed)
        ShortsRailButton("Comments", systemImage: "bubble.left",
                         caption: info?.commentCount.map(compact), action: showComments)
        ShortsRailButton(saved ? "Remove from Saved Shorts" : "Save to Saved Shorts",
                         systemImage: saved ? "bookmark.fill" : "bookmark") {
            library.toggleSavedShort(short)
        }
        .disabled(unnamed)
        ShareLink(item: VideoShare.text(for: short, link: link), preview: SharePreview(short.title)) { ShortsRailIcon(systemImage: "square.and.arrow.up") }
            .buttonStyle(.playerControl)
            .foregroundStyle(.white)
            .tooltip("Share")
            .clickable()
        Menu {
            if let wantMore { Button("Want More Like This", action: wantMore) }
            Button("Not Interested", action: notInterested)
            Button("Don't Show This Channel", action: block).disabled(short.channelId == nil)
            Divider()
            Button("Download") { downloads.start(short) }.disabled(unnamed || downloads.isDownloaded(short.id))
            Button("Description", action: showDescription)
            Button("Copy Link") {
                library.copyLink(link.absoluteString)
            }
            Divider()
            Picker("Quality", selection: Binding(get: { controller.shortsMaxHeight }, set: { controller.shortsMaxHeight = $0 })) {
                ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
            }
            if !controller.captionTracks.isEmpty {
                Picker("Captions", selection: Binding(
                    get: { controller.selectedCaption },
                    set: { track in Task { await controller.selectShortCaption(track) } }
                )) {
                    Text("Off").tag(CaptionTrack?.none)
                    ForEach(controller.captionTracks, id: \.self) { Text($0.name).tag(CaptionTrack?.some($0)) }
                }
            }
            if let tracks = controller.info.flatMap({ $0.video.id == short.id ? $0.audioTracks : nil }), !tracks.isEmpty {
                Picker("Audio Track", selection: Binding(
                    get: { controller.audioTrackID ?? tracks.first { $0.isDefault }?.id ?? "" },
                    set: { id in
                        guard let track = tracks.first(where: { $0.id == id }) else { return }
                        Task { await controller.selectAudioTrack(track) }
                    }
                )) {
                    ForEach(tracks) { Text($0.name).tag($0.id) }
                }
            }
            Picker("Playback Speed", selection: Binding(get: { controller.shortsRate }, set: { controller.shortsRate = $0 })) {
                ForEach(PlayerController.rateOptions, id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
            }
            // The video player's setting too, as on Android.
            Toggle("Ambient Mode", isOn: $ambientMode)
            Picker("Playback Mode", selection: $mode) {
                ForEach(ShortsPlaybackMode.allCases) { Text($0.title).tag($0.rawValue) }
            }
        } label: {
            ShortsRailIcon(systemImage: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.playerControl)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.white)
        .tooltip("More options")
        .clickable()
    }

    private func compact(_ count: Int) -> String { count.formatted(.number.notation(.compactName)) }
}

/// The round glass picture of a rail button.
struct ShortsRailIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .symbolSwap(systemImage)
            .font(.system(size: 16, weight: .semibold))
            .frame(width: 44, height: 44)
            .glassBackground(in: Circle())
            .evenRim()
    }
}

/// A rail button, with an optional count or word under it.
struct ShortsRailButton: View {
    let label: String
    let systemImage: String
    var shortcut: String?
    var caption: String?
    let action: () -> Void

    init(_ label: String, systemImage: String, shortcut: String? = nil, caption: String? = nil,
         action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.caption = caption
        self.action = action
    }

    var body: some View {
        VStack(spacing: 2) {
            Button(action: action) { ShortsRailIcon(systemImage: systemImage) }
                .buttonStyle(.playerControl)
                .tooltip(label, shortcut: shortcut)
                .clickable()
            if let caption {
                Text(caption).font(.caption2)
            }
        }
        .foregroundStyle(.white)
    }
}
