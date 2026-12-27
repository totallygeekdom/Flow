import SwiftUI

/// The Playback menu. Media keys also work, through `PlayerController`.
struct PlaybackCommands: Commands {
    let playerController: PlayerController

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { playerController.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Divider()
            Button("Skip Forward") { playerController.skipForward() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Skip Back") { playerController.skipBack() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Next Video") { playerController.playNextVideo() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            Button("Previous Video") { playerController.playPreviousVideo() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
            Divider()
            Button("Play in Background", systemImage: "headphones") {
                guard let tab = AppTabs.shared.playbackTab else { return }
                ListeningWindow.shared.open(player: playerController, appState: tab)
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
        }
    }
}
