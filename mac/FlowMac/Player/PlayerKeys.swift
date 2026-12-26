import SwiftUI
import AppKit
import FlowCore

/// Android's keyboard shortcuts for the player (MediaKeyboardShortcuts.kt), while a video's page
/// is showing: Space or K plays and pauses (held, it plays faster), J L and ← → skip, ↑ ↓ volume,
/// 0–9 jump, F full screen, Esc leaves it, C captions, ⇧N ⇧P next and previous, ⇧. ⇧, speed.
/// Save frame and Tab to related videos aren't here.
///
/// The mini player takes Space and K only. Android's takes none, but on a Mac the video
/// still in the corner is the one you'd expect Space to pause.
struct PlayerKeys: NSViewRepresentable {
    let controller: PlayerController
    let appState: AppState
    /// The video whose page this is; nil for the mini player.
    let videoID: String?
    /// Closes a panel over the video, saying whether there was one.
    var closePanel: (() -> Bool)? = nil
    /// The listening window takes the playback keys; there's no picture to make full screen.
    var isListeningWindow = false

    func makeNSView(context: Context) -> KeyView {
        KeyView()
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.controller = controller
        view.appState = appState
        view.videoID = videoID
        view.closePanel = closePanel
        view.isListeningWindow = isListeningWindow
    }

    static func dismantleNSView(_ view: KeyView, coordinator: ()) {
        view.stop()
    }

    final class KeyView: NSView {
        var controller: PlayerController?
        var appState: AppState?
        var videoID: String?
        var closePanel: (() -> Bool)?
        var isListeningWindow = false

        private var monitor: Any?
        /// The held Space or K: nil when up, then whether holding it sped the video up.
        private var held: (code: UInt16, boosted: Bool)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                stop()
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                    MainActor.assumeIsolated {
                        self?.handle(event) == true ? nil : event
                    }
                }
            }
        }

        func stop() {
            if held?.boosted == true { controller?.setSpeedBoost(false) }
            held = nil
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// True when the key was the player's.
        private func handle(_ event: NSEvent) -> Bool {
            guard let controller else { return false }
            if event.type == .keyUp {
                guard let key = held, key.code == event.keyCode else { return false }
                held = nil
                if key.boosted { controller.setSpeedBoost(false) } else { controller.togglePlayPause() }
                return true
            }
            guard let window, event.window === window, window.attachedSheet == nil, !isHiddenOrHasHiddenAncestor,
                  !AppLock.shared.locked,
                  isListeningWindow || (videoID == nil
                      ? appState.map { controller.showsMiniPlayer(in: $0) } == true
                      : controller.requestedID == videoID),
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  (window.firstResponder as? NSTextView)?.isEditable != true else { return false }
            let shift = event.modifierFlags.contains(.shift)
            let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if videoID == nil, !isListeningWindow, shift || (event.keyCode != 49 && typed != "k") { return false }
            if isListeningWindow, typed == "f" || typed == "c" || event.keyCode == 53 { return false }

            switch event.keyCode {
            case 49:  // Space
                return shift ? false : hold(event)
            case 123: controller.skipBack()
            case 124: controller.skipForward()
            case 126: controller.volume = min(1, controller.volume + 0.05)
            case 125: controller.volume = max(0, controller.volume - 0.05)
            case 53:  // Escape
                if OpenPopups.closeNewest() || closePanel?() == true {
                    break
                } else if appState?.isVideoFullscreen == true {
                    appState?.setVideoFullscreen(false, animated: true)
                } else if appState?.isTheaterMode == true {
                    appState?.isTheaterMode = false
                } else {
                    return false
                }
            default:
                if shift {
                    switch typed {
                    case "n": if !event.isARepeat { controller.playNextVideo() }
                    case "p": if !event.isARepeat { controller.playPreviousVideo() }
                    case ".", ">": stepSpeed(faster: true)
                    case ",", "<": stepSpeed(faster: false)
                    default: return false
                    }
                } else {
                    switch typed {
                    case "k": return hold(event)
                    case "j": controller.skipBack()
                    case "l": controller.skipForward()
                    case "f": if !event.isARepeat, let appState { appState.setVideoFullscreen(!appState.isVideoFullscreen, animated: true) }
                    case "c": if !event.isARepeat { toggleCaptions() }
                    default:
                        guard let tenth = Int(typed), (0...9).contains(tenth), controller.duration > 0 else { return false }
                        controller.seek(to: controller.duration * Double(tenth) / 10)
                    }
                }
            }
            return true
        }

        /// Space and K act on release, so that holding them can speed up instead.
        private func hold(_ event: NSEvent) -> Bool {
            guard let controller else { return false }
            if !event.isARepeat {
                held = (event.keyCode, false)
            } else if held?.boosted == false {
                let speed = UserDefaults.standard.object(forKey: "longPressPlaybackSpeed") as? Double ?? 2
                if speed > 0, controller.isPlaying {
                    controller.setSpeedBoost(true, speed: Float(speed))
                    held = (event.keyCode, true)
                }
            }
            return true
        }

        private func stepSpeed(faster: Bool) {
            guard let controller else { return }
            let options = PlayerController.rateOptions
            let next = faster ? options.first { $0 > controller.rate + 0.001 } : options.last { $0 < controller.rate - 0.001 }
            if let next { controller.chooseSpeed(next) }
        }

        private func toggleCaptions() {
            guard let controller else { return }
            let tracks = controller.captionTracks
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            let wanted = controller.selectedCaption != nil
                ? nil
                : tracks.first { $0.languageCode.hasPrefix(language) } ?? tracks.first
            Task { await controller.selectCaption(wanted) }
        }
    }
}
