import FlowCore
import SwiftUI

/// Android's download sheet: a tile per resolution, then audio-only tiles, with the sound track
/// and subtitle menus between. A sheet over the window, or a panel beside the video.
struct DownloadSheet: View {
    let video: Video
    /// Set when it's a panel in the video page's side column, which has no sheet to dismiss.
    var closePanel: (() -> Void)?
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    private var inPanel: Bool { closePanel != nil }
    @AppStorage("defaultDownloadQuality") private var defaultQuality = "720p"
    @AppStorage("lastDownloadSubtitleLanguage") private var lastSubtitle = ""
    @State private var choices: DownloadChoices?
    @State private var failure: String?
    @State private var height: Int?
    /// The codec and range picked under the tiles, which carries over to another resolution.
    @State private var format: DownloadVideoChoice?
    @State private var audioOnly: DownloadAudioChoice?
    @State private var track: DownloadAudioChoice?
    @State private var subtitle: CaptionTrack?
    @State private var allLanguages = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Download").font(inPanel ? .headline : .title2.bold())
                    if inPanel {
                        Spacer()
                        Button(action: close) { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .tooltip("Close")
                            .clickable()
                    }
                }
                Text(video.title).lineLimit(2)
                Text(video.channelName).foregroundStyle(.secondary)
                folderLine
                if downloads.isDownloaded(video.id) {
                    Label("Replaces the copy you already downloaded", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            Divider()
            ScrollView {
                if let choices {
                    content(choices).padding()
                } else if let failure {
                    Text(failure).foregroundStyle(.secondary).padding()
                } else {
                    ProgressView().padding(40).frame(maxWidth: .infinity)
                }
            }
            Divider()
            HStack {
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button(buttonTitle) { download() }
                    // Beside the video, Return is left to the rest of the page.
                    .keyboardShortcut(inPanel ? nil : .defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(choices == nil)
            }
            .padding()
        }
        .frame(width: inPanel ? nil : 520, height: inPanel ? nil : 560)
        .task { await load() }
    }

    private var folderLine: some View {
        let folder = DownloadFolder.current
        let free = ByteCountFormatter.string(fromByteCount: Int64(DownloadFolder.freeBytes(at: folder)), countStyle: .file)
        return HStack {
            Label("\(folder.path(percentEncoded: false)) · \(free) free", systemImage: "folder")
                .lineLimit(1).truncationMode(.middle)
            SettingsLink { Text("Change") }.buttonStyle(.link)
                // The Settings window opens on the page named here.
                .simultaneousGesture(TapGesture().onEnded { UserDefaults.standard.set("downloads", forKey: "settingsPage") })
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func content(_ choices: DownloadChoices) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !choices.videos.isEmpty {
                Text("Video").font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: inPanel ? 2 : 3)) {
                    ForEach(choices.videos) { best in
                        let item = option(at: best, in: choices)
                        tile(item.label, detail: size(item.bytes), badge: item.badge,
                             checked: audioOnly == nil && item.height == selected(choices)?.height) {
                            height = item.height
                            audioOnly = nil
                        }
                    }
                }
                if audioOnly == nil, let picture = selected(choices) {
                    let options = choices.formats.filter { $0.height == picture.height }
                    if options.count > 1 {
                        Picker("Format", selection: Binding(get: { picture.id }, set: { id in
                            format = options.first { $0.id == id }
                        })) {
                            ForEach(options) { Text($0.hdr ? "\($0.codecLabel) HDR" : $0.codecLabel).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }
            }
            if !choices.unsaveable.isEmpty {
                ForEach(choices.unsaveable) { item in
                    Label(whyNot(item), systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if audioOnly == nil, !choices.videos.isEmpty {
                if choices.audioTracks.count > 1 {
                    Picker("Audio track", selection: $track) {
                        ForEach(choices.audioTracks) { Text(trackLabel($0)).tag(Optional($0)) }
                    }
                }
                if !subtitleOptions(choices).isEmpty {
                    Picker("Subtitles", selection: $subtitle) {
                        Text("Off").tag(CaptionTrack?.none)
                        ForEach(subtitleOptions(choices)) { Text(subtitleLabel($0)).tag(Optional($0)) }
                    }
                }
            }
            if !choices.audios.isEmpty {
                Text("Audio only").font(.headline)
                let shown = allLanguages ? choices.audios : choices.primaryAudios
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2)) {
                    ForEach(shown) { item in
                        tile("\(item.format) \(item.kbps) kbps", detail: audioDetail(item), badge: nil,
                             checked: audioOnly == item) { audioOnly = item }
                    }
                }
                if shown.count < choices.audios.count {
                    Button("All languages") { allLanguages = true }.buttonStyle(.link)
                }
            }
        }
    }

    private func tile(_ title: String, detail: String?, badge: String?, checked: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).bold()
                    if let badge {
                        Text(badge).font(.caption2.bold())
                            .padding(.horizontal, 4).background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                Text(detail ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(checked ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(checked ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    private func selected(_ choices: DownloadChoices) -> DownloadVideoChoice? {
        let best = choices.videos.first { $0.height == height }
            ?? choices.video(preferredHeight: Int(defaultQuality.dropLast()) ?? 720)
        return best.map { option(at: $0, in: choices) }
    }

    /// As on Android, the picked codec and range when that resolution has them, else its own pick.
    private func option(at best: DownloadVideoChoice, in choices: DownloadChoices) -> DownloadVideoChoice {
        choices.formats.first { $0.height == best.height && $0.codec == format?.codec && $0.hdr == format?.hdr } ?? best
    }

    private func whyNot(_ item: DownloadVideoChoice) -> String {
        item.codec == "av1"
            ? "\(item.label) can't be saved: YouTube only has it in AV1, which this Mac can't play."
            : "\(item.label) can't be saved: YouTube only has it as VP9 in a WebM file, which macOS can't read."
    }

    private func subtitleOptions(_ choices: DownloadChoices) -> [CaptionTrack] {
        let preferred = UserDefaults.standard.string(forKey: "preferredSubtitleLanguage") ?? "none"
        let translation = CaptionParser.translation(of: choices.captions,
                                                    offered: choices.captionTranslationLanguages, into: preferred)
        return CaptionParser.ordered(choices.captions, preferredLanguage: preferred) + [translation].compactMap { $0 }
    }

    private func subtitleLabel(_ track: CaptionTrack) -> String {
        track.isAutomatic && !track.isTranslated && !track.name.contains("(") ? "\(track.name) (auto-generated)" : track.name
    }

    private func trackLabel(_ item: DownloadAudioChoice) -> String {
        guard let language = item.language else { return "Original" }
        return item.isOriginal && !language.localizedCaseInsensitiveContains("original") ? "\(language) · Original" : language
    }

    private func audioDetail(_ item: DownloadAudioChoice) -> String? {
        let parts = [size(item.bytes), item.language, item.isOriginal ? nil : "Dubbed"].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func size(_ bytes: Int) -> String? {
        bytes > 0 ? "~" + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) : nil
    }

    private var buttonTitle: String {
        if let audioOnly { return "Download \(audioOnly.format) \(audioOnly.kbps) kbps" }
        guard let choices, let video = selected(choices) else { return "Download" }
        return "Download " + [video.label, size(video.bytes)].compactMap { $0 }.joined(separator: " · ")
    }

    private func load() async {
        do {
            let loaded = try await SharedEngine.downloadChoices(videoId: video.id)
            track = loaded.defaultAudio.flatMap { main in loaded.audioTracks.first { $0.trackId == main.trackId } }
            if !lastSubtitle.isEmpty {
                subtitle = CaptionParser.bestMatch(in: loaded.captions, language: lastSubtitle)
            }
            if loaded.videos.isEmpty { audioOnly = loaded.defaultAudio }
            choices = loaded
        } catch {
            failure = error.localizedDescription
        }
    }

    private func download() {
        guard let choices else { return }
        let request: DownloadRequest
        if let audioOnly {
            request = DownloadRequest(height: 0, audioItag: audioOnly.itag, audioTrackId: audioOnly.trackId,
                                      audioOnly: true, subtitle: "")
        } else {
            let picture = selected(choices)
            let offered = !subtitleOptions(choices).isEmpty
            if offered { lastSubtitle = subtitle?.languageCode ?? "" }
            request = DownloadRequest(
                height: picture?.height ?? 0, videoItag: picture?.stream.itag,
                audioItag: track?.itag, audioTrackId: track?.trackId,
                subtitle: offered ? subtitle?.languageCode ?? "" : nil,
                subtitleAutomatic: subtitle?.isAutomatic ?? false,
                subtitleTranslated: subtitle?.isTranslated ?? false)
        }
        downloads.enqueue(video, request)
        close()
    }

    private func close() {
        if let closePanel { closePanel() } else { dismiss() }
    }
}
