import SwiftUI
import FlowCore

// The full screen bar's gear and moon, as real Mac menus like More beside them. What a menu can't
// hold (the speed slider, the equalizer, a typed time, a note) asks for Player Settings' pop-up
// through `popup`.
//
// Each is a view of its own, handed only a binding, so the player's clock doesn't rebuild an open
// menu and close its submenus.

/// Every one of Player Settings' rows, under the same conditions.
struct FullScreenSettingsMenu: View {
    @Binding var popup: PlayerSettingsPage?

    @Environment(PlayerController.self) private var controller
    @AppStorage("speedSliderEnabled") private var speedSlider = false
    @AppStorage("videoVolumeNormalization") private var normalizeVolume = true
    @AppStorage("videoStableVolume") private var stableVolume = false
    @AppStorage("skipSilenceEnabled") private var skipSilence = false
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("fullscreenZoomToFill") private var zoomToFill = false
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = false
    @AppStorage("notesEnabled") private var personalNotes = true
    @AppStorage("videoNotesEnabled") private var videoNotes = true

    var body: some View {
        Menu {
            Menu("Quality: \(qualitySummary)") {
                choice("Auto", controller.chosenQuality == 0) { controller.chooseQuality(0) }
                ForEach(controller.qualityChoices) { quality in
                    choice(quality.label, controller.chosenQuality == quality.height) {
                        controller.chooseQuality(quality.height)
                    }
                }
            }
            Menu("Playback Speed: \(rateLabel(controller.rate))") {
                ForEach(PlayerController.rateOptions, id: \.self) { rate in
                    choice(rateLabel(rate), controller.rate == rate) { controller.chooseSpeed(rate) }
                }
                if speedSlider {
                    Divider()
                    Button("Speed Slider…") { popup = .speed }
                }
            }
            if !controller.captionTracks.isEmpty {
                Menu("Subtitles: \(controller.selectedCaption?.name ?? "Off")") {
                    choice("Off", controller.selectedCaption == nil) { Task { await controller.selectCaption(nil) } }
                    ForEach(controller.captionTracks) { track in
                        choice(track.isAutomatic && !track.isTranslated ? "\(track.name) (auto)" : track.name,
                               controller.selectedCaption == track) { Task { await controller.selectCaption(track) } }
                    }
                    Divider()
                    SettingsLink { Text("Subtitle Style…") }
                }
            }
            Menu("Sleep Timer") { SleepTimerItems(popup: $popup) }
            Divider()
            Menu("Playback") { playbackItems }
            Menu("Audio") { soundItems }
            Menu("Display") {
                Toggle("Ambient Mode", isOn: $ambientMode)
                Toggle("Ambient Glow", isOn: $ambientGlow)
                Toggle("Zoom to Fill Screen", isOn: $zoomToFill)
                Toggle("Stats for Nerds", isOn: Binding(
                    get: { controller.showsStats }, set: { controller.showsStats = $0 }
                ))
            }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("Player Settings")
    }

    @ViewBuilder
    private var playbackItems: some View {
        Toggle("Loop Video", isOn: Binding(get: { controller.isLooping }, set: { controller.isLooping = $0 }))
        Toggle("Autoplay Next", isOn: Binding(get: { controller.autoplay }, set: { controller.autoplay = $0 }))
            .disabled(controller.isLooping)
        if sponsorBlockEnabled, !controller.sponsorSegments.isEmpty {
            Toggle("SponsorBlock for This Video", isOn: Binding(
                get: { !controller.isSponsorBlockOffForVideo },
                set: { if $0 == controller.isSponsorBlockOffForVideo { controller.toggleSponsorBlockForVideo() } }
            ))
        }
        Divider()
        if personalNotes, videoNotes, let info = controller.info, !info.isLive {
            Button("Add Note at Current Time…") { popup = .note }
        }
        Button(controller.isPictureInPictureActive ? "Exit Picture in Picture" : "Picture in Picture") {
            controller.togglePictureInPicture()
        }
        Button("Save Frame") {
            Task {
                await controller.saveFrame()
                // The pop-up shows this under its row; a menu has closed by now.
                if let message = controller.frameMessage {
                    controller.announce(message)
                    controller.frameMessage = nil
                }
            }
        }
    }

    @ViewBuilder
    private var soundItems: some View {
        let tracks = controller.info?.audioTracks ?? []
        if !tracks.isEmpty {
            Menu("Audio Track") {
                ForEach(tracks) { track in
                    choice(track.name, controller.audioTrackID.map { $0 == track.id } ?? track.isDefault) {
                        Task { await controller.selectAudioTrack(track) }
                    }
                }
            }
        }
        Button(AudioEffects.shared.equalizer.enabled ? "Equalizer…" : "Equalizer (Off)…") { popup = .equalizer }
        Toggle("Skip Silence", isOn: Binding(get: { skipSilence }, set: {
            skipSilence = $0
            Task { await controller.skipSilenceChanged() }
        }))
        Toggle("Normalize Volume", isOn: Binding(get: { normalizeVolume }, set: {
            normalizeVolume = $0
            controller.applyVolume()
        }))
        Toggle("Stable Volume", isOn: Binding(get: { stableVolume }, set: {
            stableVolume = $0
            Task { await controller.stableVolumeChanged() }
        }))
        .disabled(!controller.hasStableVolume)
        if !controller.hasStableVolume {
            Text("Stable volume isn't available for this video")
        }
    }

    /// A menu row with a checkmark when it's the one in use.
    private func choice(_ title: String, _ chosen: Bool, pick: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { chosen }, set: { _ in pick() }))
    }

    /// What's playing, marked when Auto picked it, as Android's row does.
    private var qualitySummary: String {
        let playing = controller.playingHeight > 0 ? "\(controller.playingHeight)p" : nil
        if controller.maxHeight == 0 { return playing.map { "Auto (\($0))" } ?? "Auto" }
        return playing ?? "\(controller.maxHeight)p"
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "Normal" : "\(rate.formatted())×"
    }
}

struct FullScreenSleepMenu: View {
    @Binding var popup: PlayerSettingsPage?
    @Environment(PlayerController.self) private var controller

    var body: some View {
        Menu {
            SleepTimerItems(popup: $popup)
        } label: {
            Image(systemName: controller.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("Sleep Timer")
    }
}

/// Android's sleep timer choices, or the running timer and a way to stop it.
private struct SleepTimerItems: View {
    @Binding var popup: PlayerSettingsPage?
    @Environment(PlayerController.self) private var controller
    @AppStorage("sleepTimerCloseAppOnExpiry") private var closeApp = false

    var body: some View {
        if let timer = controller.sleepTimer {
            // The time it stops, since a menu's text doesn't count down.
            if let fireAt = timer.fireAt {
                Text("Stops at \(fireAt.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("Stops at the end of this video")
            }
            if timer.closeApp { Text("App will close when timer ends") }
            Button("Cancel Timer") { controller.cancelSleepTimer() }
        } else {
            ForEach([10, 15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("\(minutes) Minutes") { controller.startSleepTimer(minutes: minutes, closeApp: closeApp) }
            }
            Button("End of Video") { controller.startSleepTimerAtEndOfVideo(closeApp: closeApp) }
            Button("Custom Time…") { popup = .sleepTimer }
            Divider()
            Toggle("Close App When Timer Ends", isOn: $closeApp)
        }
    }
}
