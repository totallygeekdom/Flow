import FlowCore
import SwiftUI

/// Android's download sheet, in the style picked in Settings. Classic lists every resolution and
/// audio-only file; Compact has an editable title, menus and a connection count. It's a sheet over
/// the window, or a panel beside the video.
struct DownloadSheet: View {
    let video: Video
    /// Set when it's a panel in the video page's side column, which has no sheet to dismiss.
    var closePanel: (() -> Void)?
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var playerController
    @Environment(\.dismiss) private var dismiss
    private var inPanel: Bool { closePanel != nil }
    @AppStorage("downloadDialogStyle") private var style = "FULL"
    @AppStorage("defaultDownloadQuality") private var defaultQuality = "720p"
    @AppStorage("lastDownloadSubtitleLanguage") private var lastSubtitle = ""
    // What Compact opens on next time.
    @AppStorage("lastDownloadType") private var lastType = ""
    @AppStorage("lastDownloadHeight") private var lastHeight = 0
    @AppStorage("lastDownloadCodec") private var lastCodec = ""
    @AppStorage("lastDownloadAudioLabel") private var lastAudioLabel = ""
    @AppStorage("downloadThreads") private var savedThreads = 3
    @State private var choices: DownloadChoices?
    @State private var failure: String?
    @State private var height: Int?
    /// The codec and range picked under the list, which carries over to another resolution.
    @State private var format: DownloadVideoChoice?
    @State private var audioOnly: DownloadAudioChoice?
    @State private var track: DownloadAudioChoice?
    @State private var subtitle: CaptionTrack?
    @State private var allLanguages = false
    // Compact's own fields.
    @State private var title = ""
    @State private var threads = 3
    @State private var audioMode = false
    @State private var codec = ""
    @State private var compactAudio: DownloadAudioChoice?
    private var compact: Bool { style == "COMPACT" }

    var body: some View {
        VStack(spacing: 0) {
            if inPanel {
                PanelHeader(title: heading, onClose: close)
            } else {
                Text(heading).font(.headline).padding(.top, 16)
            }
            Form {
                if downloads.isDownloaded(video.id) {
                    Label("Replaces the copy you already downloaded", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                if !compact { videoHeader }
                if let choices {
                    if compact { compactSections(choices) } else { classicSections(choices) }
                } else if let failure {
                    Text(failure).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .formStyle(.grouped)
            // The panel's or sheet's own glass shows through.
            .scrollContentBackground(.hidden)
            HStack {
                Button("Cancel", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.glass)
                Spacer()
                Button(buttonTitle) { download() }
                    // Beside the video, Return is left to the rest of the page.
                    .keyboardShortcut(inPanel ? nil : .defaultAction)
                    .buttonStyle(.glassProminent)
                    .disabled(choices == nil)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding()
        }
        .frame(width: inPanel ? nil : 440, height: inPanel ? nil : 560)
        .task { await load() }
    }

    private var heading: String { compact ? "Download video" : "Download" }

    private var videoHeader: some View {
        let folder = DownloadFolder.current
        let free = ByteCountFormatter.string(fromByteCount: Int64(DownloadFolder.freeBytes(at: folder)), countStyle: .file)
        return Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(video.title).lineLimit(2)
                Text(video.channelName).foregroundStyle(.secondary)
            }
            LabeledContent {
                SettingsLink { Text("Change") }
                    // The Settings window opens on the page named here.
                    .simultaneousGesture(TapGesture().onEnded { UserDefaults.standard.set("downloads", forKey: "settingsPage") })
            } label: {
                Label(folder.lastPathComponent, systemImage: "folder")
                Text("\(free) free")
            }
            // The whole path, without taking a line for it.
            .hoverHelp(folder.path(percentEncoded: false))
        }
    }

    @ViewBuilder
    private func classicSections(_ choices: DownloadChoices) -> some View {
        if !choices.videos.isEmpty {
            Section("Video") {
                ForEach(choices.videos) { best in
                    let item = option(at: best, in: choices)
                    row(item.label, badge: item.badge, detail: size(item.bytes),
                        checked: audioOnly == nil && item.height == selected(choices)?.height) {
                        height = item.height
                        audioOnly = nil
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
                    }
                }
            }
        }
        if !choices.unsaveable.isEmpty {
            Section {
                ForEach(choices.unsaveable) { item in
                    Label(whyNot(item), systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        if audioOnly == nil, !choices.videos.isEmpty,
           choices.audioTracks.count > 1 || !subtitleOptions(choices).isEmpty {
            Section { trackPickers(choices) }
        }
        if !choices.audios.isEmpty {
            let shown = allLanguages ? choices.audios : choices.primaryAudios
            Section("Audio only") {
                ForEach(shown) { item in
                    row("\(item.format) \(item.kbps) kbps", badge: nil, detail: audioDetail(item),
                        checked: audioOnly == item) { audioOnly = item }
                }
                if shown.count < choices.audios.count {
                    Button("All languages") { allLanguages = true }
                        .buttonStyle(.link)
                        .clickable()
                }
            }
        }
    }

    @ViewBuilder
    private func compactSections(_ choices: DownloadChoices) -> some View {
        Section {
            TextField("Title", text: $title)
            if !choices.videos.isEmpty, !choices.audios.isEmpty {
                Picker("Type", selection: $audioMode) {
                    Text("Video").tag(false)
                    Text("Audio").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        Section {
            if !audioMode, let picture = compactPicture(choices) {
                Picker("Quality", selection: Binding(get: { picture.height }, set: { height = $0; codec = "" })) {
                    ForEach(choices.videos) { item in
                        Text([item.label, size(compactPicture(choices, at: item.height)?.bytes ?? 0)]
                            .compactMap { $0 }.joined(separator: " · "))
                            .tag(item.height)
                    }
                }
                Picker("Format", selection: Binding(get: { picture.codec }, set: { codec = $0 })) {
                    ForEach(codecs(choices, at: picture.height)) { Text("\($0.codecLabel) · MP4").tag($0.codec) }
                }
                trackPickers(choices)
            } else if audioMode, !choices.audios.isEmpty {
                Picker("Audio", selection: $compactAudio) {
                    ForEach(choices.audios) { Text(audioLabel($0)).tag(Optional($0)) }
                }
            } else {
                Text("No streams to download.").foregroundStyle(.secondary)
            }
        }
        Section {
            Stepper(value: $threads, in: 1...8) {
                Text("Connections")
                Text("\(threads)")
            }
        }
    }

    @ViewBuilder
    private func trackPickers(_ choices: DownloadChoices) -> some View {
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

    private func row(_ title: String, badge: String?, detail: String?, checked: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(checked ? 1 : 0)
                Text(title)
                if let badge {
                    Text(badge).font(.caption2.bold()).foregroundStyle(.secondary)
                }
                Spacer()
                Text(detail ?? "").foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    /// One entry per codec at a resolution, as Compact's Format menu lists them.
    private func codecs(_ choices: DownloadChoices, at height: Int) -> [DownloadVideoChoice] {
        var seen = Set<String>()
        return choices.formats.filter { $0.height == height && seen.insert($0.codec).inserted }
    }

    /// The stream Compact would save: Android's order is the codec picked here, then the default
    /// download codec, then the last one used.
    private func compactPicture(_ choices: DownloadChoices, at wanted: Int? = nil) -> DownloadVideoChoice? {
        let playing = playerController.requestedID == video.id
            ? Int(playerController.player.currentItem?.presentationSize.height ?? 0) : 0
        let chosen = wanted
            ?? [height ?? 0, lastHeight, playing].first { h in choices.videos.contains { $0.height == h } }
            ?? choices.videos.first?.height
        guard let chosen else { return nil }
        let offered = codecs(choices, at: chosen)
        let order = [codec, DownloadCodec.preferredKey ?? "", lastCodec]
        return order.lazy.compactMap { key in offered.first { $0.codec == key } }.first ?? offered.first
    }

    private func audioLabel(_ item: DownloadAudioChoice) -> String {
        ["\(item.format) · \(item.kbps)kbps", item.language].compactMap { $0 }.joined(separator: " · ")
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

    private func subtitleOptions(_ choices: DownloadChoices) -> [CaptionTrack] { choices.captions }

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
        if compact { return "Download" }
        if let audioOnly { return "Download \(audioOnly.format) \(audioOnly.kbps) kbps" }
        guard let choices, let video = selected(choices) else { return "Download" }
        return "Download " + [video.label, size(video.bytes)].compactMap { $0 }.joined(separator: " · ")
    }

    private func load() async {
        do {
            let loaded = try await SharedEngine.downloadChoices(videoId: video.id)
            track = loaded.defaultAudio.flatMap { main in loaded.audioTracks.first { $0.trackId == main.trackId } }
            if !lastSubtitle.isEmpty {
                subtitle = SharedCaptions.bestMatch(in: loaded.captions, language: lastSubtitle)
            }
            if loaded.videos.isEmpty { audioOnly = loaded.defaultAudio }
            title = video.title.isEmpty ? loaded.title : video.title
            threads = min(max(savedThreads, 1), 8)
            audioMode = (lastType == "AUDIO" && !loaded.audios.isEmpty) || loaded.videos.isEmpty
            // The last file picked, when it's still the same sound track; else Android's usual one.
            compactAudio = loaded.audios.first {
                audioLabel($0) == lastAudioLabel && $0.trackId == loaded.defaultAudio?.trackId
                    && $0.isOriginal == loaded.defaultAudio?.isOriginal
            } ?? loaded.defaultAudio
            choices = loaded
        } catch {
            failure = error.localizedDescription
        }
    }

    private func download() {
        guard let choices else { return }
        var request: DownloadRequest
        if let audio = compact ? (audioMode ? compactAudio : nil) : audioOnly {
            request = DownloadRequest(height: 0, audioItag: audio.itag, audioTrackId: audio.trackId,
                                      audioOnly: true, subtitle: "")
            if compact {
                lastType = "AUDIO"
                lastAudioLabel = audioLabel(audio)
            }
        } else {
            let picture = compact ? compactPicture(choices) : selected(choices)
            if compact, let picture {
                lastType = "VIDEO"
                lastHeight = picture.height
                lastCodec = picture.codec
            }
            let offered = !subtitleOptions(choices).isEmpty
            if offered { lastSubtitle = subtitle?.languageCode ?? "" }
            request = DownloadRequest(
                height: picture?.height ?? 0, videoItag: picture?.stream.itag,
                audioItag: track?.itag, audioTrackId: track?.trackId,
                subtitle: offered ? subtitle?.languageCode ?? "" : nil,
                subtitleAutomatic: subtitle?.isAutomatic ?? false,
                subtitleTranslated: subtitle?.isTranslated ?? false)
        }
        var saved = video
        if compact {
            savedThreads = threads
            let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty {
                saved.title = typed
                request.title = typed
            }
        }
        downloads.enqueue(saved, request)
        close()
    }

    private func close() {
        if let closePanel { closePanel() } else { dismiss() }
    }
}
