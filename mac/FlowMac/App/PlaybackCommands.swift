import SwiftUI

/// The Playback menu. Media keys also work, through `PlayerController`.
struct PlaybackCommands: Commands {
    let playerController: PlayerController

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { playerController.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Divider()
            Button("Skip Forward 10 Seconds") { playerController.skip(by: 10) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Skip Back 10 Seconds") { playerController.skip(by: -10) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
        }
    }
}
