import SwiftUI
import os
import FlowCore

/// A panel of the video page. Android opens these as sheets, or beside the video on a tablet;
/// here one at a time takes the top of the right column, as YouTube shows a playlist. With no
/// side column (full screen, or a narrow window) the player's buttons open popovers instead.
enum VideoPanel: Equatable {
    /// The queue isn't a panel of its own state: it's what the column shows when nothing else is open.
    case queue
    case chapters
    case transcript
    case liveChat
    case collaborators
    case download
    /// Full screen only: the page shows these two under the video.
    case comments
    case description
}

enum PlayerSettingsPage: Equatable {
    case main, quality, speed, captions, audio, equalizer, sleepTimer, cast, note
    /// The groups behind the short first page, as YouTube keeps its own menu short.
    case playback, sound, display

    /// Where the back button leads.
    var parent: PlayerSettingsPage {
        switch self {
        case .audio, .equalizer: .sound
        case .note: .playback
        default: .main
        }
    }
}

/// The heading every side panel shares: its title, and the button that closes it.
struct PanelHeader: View {
    let title: String
    var subtitle: String?
    /// Set on a page inside a panel, to go back to the panel's first page.
    var onBack: (() -> Void)?
    /// A panel's own menu, beside the close button.
    var accessory: AnyView?
    /// Nil in a pop-up, which closes by a click outside or Esc.
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                IconButton("Back", systemImage: "chevron.left", action: onBack)
                    .buttonStyle(.borderless)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            accessory
            if let onClose {
                IconButton("Close", systemImage: "xmark", action: onClose)
                    .buttonStyle(.borderless)
            }
        }
        .padding(12)
    }
}

/// A full-width row of a side panel: a name, then the current value or a tick.
private struct PanelRow: View {
    let title: String
    var value: String?
    var isChosen = false
    var opensPage = false
    let action: () -> Void

    var body: some View {
        Button {
            popupLog.notice("row pressed: \(title, privacy: .public)")
            action()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
                if opensPage { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// `log show --predicate 'category == "popup"' --last 1h`, for rows that don't respond.
private let popupLog = Logger(subsystem: "io.github.aedev.flow.mac", category: "popup")

/// Android's player settings sheet: quality, speed, captions and picture in picture.
struct PlayerSettingsPanel: View {
    let page: PlayerSettingsPage
    /// Where the pop-up started: the gear's first page, or the page a player button opened.
    var root = PlayerSettingsPage.main
    var open: (PlayerSettingsPage) -> Void
    var close: () -> Void = {}
    @Environment(PlayerController.self) private var controller
    @AppStorage("speedSliderEnabled") private var speedSlider = false
    @AppStorage("videoVolumeNormalization") private var normalizeVolume = true
    @AppStorage("videoStableVolume") private var stableVolume = false
    @AppStorage("skipSilenceEnabled") private var skipSilence = false
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("fullscreenZoomToFill", store: .standard) private var zoomToFill = false
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = false
    @AppStorage("notesEnabled") private var personalNotes = true
    @AppStorage("videoNotesEnabled") private var videoNotes = true
    @Environment(LibraryModel.self) private var library
    @State private var noteDraft = ""
    /// The page's own height: the pop-up is as tall as what's on it, and scrolls past `tallest`.
    @State private var rowsHeight: CGFloat = 320
    private static let tallest: CGFloat = 420

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: title, onBack: page == .main || page == root ? nil : { open(page.parent) })
            Divider()
            ScrollView {
                VStack(spacing: 0) { rows }
                    .padding(.vertical, 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
            }
            .frame(height: min(rowsHeight, Self.tallest))
            .scrollBounceBehavior(.basedOnSize)
        }
        .animation(.easeInOut(duration: 0.2), value: rowsHeight)
        .onAppear { popupLog.notice("opened on \(title, privacy: .public)") }
        .onChange(of: page) { popupLog.notice("page now \(title, privacy: .public)") }
        .onDisappear { popupLog.notice("closed on \(title, privacy: .public)") }
        // A press that lands in the pop-up but on no button shows here and not above.
        .simultaneousGesture(TapGesture().onEnded { popupLog.notice("click in the pop-up") })
    }

    private var title: String {
        switch page {
        case .main: "Player Settings"
        case .quality: "Quality"
        case .speed: "Playback Speed"
        case .captions: "Captions"
        case .audio: "Audio Track"
        case .equalizer: "Equalizer"
        case .sleepTimer: "Sleep Timer"
        case .cast: CastModel.shared.isCasting ? "Casting" : "Cast to Device"
        case .note: "Note"
        case .playback: "Playback"
        case .sound: "Audio"
        case .display: "Display"
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch page {
        case .main:
            mainRows
        case .quality:
            PanelRow(title: "Auto", isChosen: controller.chosenQuality == 0) { controller.chooseQuality(0) }
            ForEach(controller.qualityChoices) { choice in
                PanelRow(title: choice.label, isChosen: controller.chosenQuality == choice.height) {
                    controller.chooseQuality(choice.height)
                }
            }
        case .speed:
            if speedSlider {
                SpeedSliderPanel(inSidePanel: true)
            } else {
                ForEach(PlayerController.rateOptions, id: \.self) { rate in
                    PanelRow(title: rateLabel(rate), isChosen: controller.rate == rate) { controller.chooseSpeed(rate) }
                }
            }
        case .captions:
            PanelRow(title: "Off", isChosen: controller.selectedCaption == nil) {
                Task { await controller.selectCaption(nil) }
            }
            ForEach(controller.captionTracks) { track in
                PanelRow(title: track.isAutomatic && !track.isTranslated ? "\(track.name) (auto)" : track.name,
                         isChosen: controller.selectedCaption == track) {
                    Task { await controller.selectCaption(track) }
                }
            }
            Divider()
            SettingsButton { Text("Subtitle Style…") }
                .padding(12)
        case .audio:
            ForEach(audioTracks) { track in
                PanelRow(title: track.name, isChosen: isChosen(track)) {
                    Task { await controller.selectAudioTrack(track) }
                }
            }
        case .equalizer:
            EqualizerQuickPanel().padding(12)
        case .playback:
            playbackRows
        case .sound:
            soundRows
        case .display:
            displayRows
        case .cast:
            CastPanel(inSidePanel: true, onClose: close)
        case .sleepTimer:
            SleepTimerPanel(inSidePanel: true)
        case .note:
            noteEditor
        }
    }

    /// What's playing, marked when Auto picked it, as Android's row does.
    private var qualitySummary: String {
        let playing = controller.playingHeight > 0 ? "\(controller.playingHeight)p" : nil
        if controller.maxHeight == 0 { return playing.map { "Auto (\($0))" } ?? "Auto" }
        return playing ?? "\(controller.maxHeight)p"
    }

    private var audioTracks: [AudioTrackChoice] { controller.info?.audioTracks ?? [] }

    private func isChosen(_ track: AudioTrackChoice) -> Bool {
        controller.audioTrackID.map { $0 == track.id } ?? track.isDefault
    }

    /// The first page is what you change most; every other Android setting is one step behind it.
    @ViewBuilder
    private var mainRows: some View {
        PanelRow(title: "Quality", value: qualitySummary, opensPage: true) { open(.quality) }
        PanelRow(title: "Playback Speed", value: rateLabel(controller.rate), opensPage: true) { open(.speed) }
        if !controller.captionTracks.isEmpty {
            PanelRow(title: "Subtitles", value: controller.selectedCaption?.name ?? "Off", opensPage: true) {
                open(.captions)
            }
        }
        PanelRow(title: "Cast to TV", opensPage: true) { open(.cast) }
        PanelRow(title: "Sleep Timer", opensPage: true) { open(.sleepTimer) }
        Divider().padding(.vertical, 4)
        PanelRow(title: "Playback", opensPage: true) { open(.playback) }
        PanelRow(title: "Audio", opensPage: true) { open(.sound) }
        PanelRow(title: "Display", opensPage: true) { open(.display) }
    }

    @ViewBuilder
    private var playbackRows: some View {
        @Bindable var controller = controller

        switchRow("Loop Video", isOn: $controller.isLooping)
        switchRow("Autoplay Next", isOn: $controller.autoplay)
            .disabled(controller.isLooping)
        if sponsorBlockEnabled, !controller.sponsorSegments.isEmpty {
            switchRow("SponsorBlock for This Video", isOn: Binding(
                get: { !controller.isSponsorBlockOffForVideo },
                set: { if $0 == controller.isSponsorBlockOffForVideo { controller.toggleSponsorBlockForVideo() } }
            ))
        }
        if personalNotes, videoNotes, let info = controller.info, !info.isLive {
            let stamp = Video.format(seconds: controller.currentTime) ?? "0:00"
            PanelRow(title: "Note at \(stamp)", opensPage: true) {
                let existing = library.data.videoNotes[info.video.id] ?? ""
                noteDraft = existing.isEmpty ? "\(stamp) " : "\(existing)\n\(stamp) "
                open(.note)
            }
        }
        PanelRow(title: controller.isPictureInPictureActive ? "Exit Picture in Picture" : "Picture in Picture") {
            controller.togglePictureInPicture()
        }
        PanelRow(title: "Save Frame") { Task { await controller.saveFrame() } }
        if let message = controller.frameMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { controller.frameMessage = nil }
                }
        }
    }

    @ViewBuilder
    private var soundRows: some View {
        if !audioTracks.isEmpty {
            PanelRow(title: "Audio Track", value: audioTracks.first(where: isChosen)?.name, opensPage: true) {
                open(.audio)
            }
        }
        PanelRow(title: "Equalizer", value: AudioEffects.shared.equalizer.enabled ? AudioEffects.shared.equalizer.presetName : "Off", opensPage: true) {
            open(.equalizer)
        }
        switchRow("Skip Silence", isOn: $skipSilence)
            .tooltip("Skip parts with no audio")
            .onChange(of: skipSilence) { Task { await controller.skipSilenceChanged() } }
        switchRow("Normalize Volume", isOn: $normalizeVolume)
            .tooltip("Turn loud videos down to the same level, like youtube.com")
            .onChange(of: normalizeVolume) { controller.applyVolume() }
        switchRow("Stable Volume", isOn: $stableVolume)
            .tooltip("Even out loud and quiet parts")
            .disabled(!controller.hasStableVolume)
            .onChange(of: stableVolume) { Task { await controller.stableVolumeChanged() } }
        if !controller.hasStableVolume {
            Text("Stable volume isn't available for this video")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
        }
    }

    @ViewBuilder
    private var displayRows: some View {
        @Bindable var controller = controller

        switchRow("Ambient Mode", isOn: $ambientMode)
        switchRow("Ambient Glow", isOn: $ambientGlow)
        switchRow("Zoom to Fill Screen", isOn: $zoomToFill)
        switchRow("Stats for Nerds", isOn: $controller.showsStats)
    }

    private var noteEditor: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $noteDraft)
                .font(.body)
                .frame(minHeight: 160)
            Button("Save") {
                if let video = controller.info?.video { library.setNote(noteDraft, on: video) }
                open(.playback)
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(12)
    }

    private func section(_ name: String) -> some View {
        Text(name)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "Normal" : "\(rate.formatted())×"
    }
}
