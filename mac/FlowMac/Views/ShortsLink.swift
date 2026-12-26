import FlowCore
import SwiftUI

/// Android's "Disable Shorts Player", which switching Shorts off does too: a Short then plays on
/// the video page like any video.
enum ShortsPlayerChoice {
    static var isDisabled: Bool {
        UserDefaults.standard.bool(forKey: "disableShortsPlayer")
            || !(UserDefaults.standard.object(forKey: "shortsContentEnabled") as? Bool ?? true)
    }
}

/// A Short to click: into the Shorts player, or the video page when that player is off.
struct ShortsLink<Content: View>: View {
    let selection: ShortsSelection
    @ViewBuilder let content: Content

    @AppStorage("disableShortsPlayer") private var disabled = false
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true

    init(_ selection: ShortsSelection, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    var body: some View {
        if disabled || !shortsEnabled, let short = selection.shorts[safe: selection.index] {
            VideoLink(short) { content }
        } else {
            PageLink(selection) { content }
        }
    }
}

extension AppState {
    /// `ShortsLink` for places that decide after the click.
    func openShorts(_ selection: ShortsSelection) {
        if ShortsPlayerChoice.isDisabled, let short = selection.shorts[safe: selection.index] {
            open(short)
        } else {
            path.append(selection)
        }
    }

    /// Android's "Shorts Player" answer: the video page closes and the Short's own player opens
    /// on it, with the feed to follow.
    @MainActor
    func moveToShortsPlayer(_ video: Video, controller: PlayerController) {
        setVideoFullscreen(false)
        isTheaterMode = false
        openedVideo = nil
        controller.stop()
        var short = video
        short.isShort = true
        path.append(ShortsSelection(shorts: [short], index: 0, seeded: true))
    }
}
