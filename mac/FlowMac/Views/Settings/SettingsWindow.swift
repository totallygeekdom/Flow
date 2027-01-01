import SwiftUI

/// The Settings window, as an ordinary single window rather than SwiftUI's `Settings` scene.
///
/// That scene keeps its window from being resized. Putting the style back by hand meant SwiftUI
/// took it off again on every update, and the green button flickered while a page scrolled.
/// A `Window` has no such rule, so the app supplies what `Settings` gave: the menu item and ⌘,.
struct SettingsWindow<Content: View>: Scene {
    static var id: String { "settings" }
    @ViewBuilder let content: () -> Content

    var body: some Scene {
        Window("Settings", id: Self.id) {
            content()
                .windowFullScreenBehavior(.disabled)
        }
        // The full-height title bar, as the main window and System Settings have.
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 780, height: 600)
        // Only opened when asked for, never brought back at launch.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        // Drops the Window menu's "Settings" entry; the menu item below is the way in.
        .commandsRemoved()
        .commands { SettingsCommands() }
    }
}

/// The page something outside the window wants shown, whether or not the window is open already.
@MainActor @Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var requestedPage: String?
}

/// Flow > About Flow and Flow > Settings…
private struct SettingsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // Settings has an About page, so there is no separate About window.
        CommandGroup(replacing: .appInfo) {
            Button("About \(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Flow")") {
                SettingsRouter.shared.requestedPage = SettingsPage.about.id
                openWindow(id: SettingsWindow<EmptyView>.id)
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: SettingsWindow<EmptyView>.id) }
                .keyboardShortcut(",")
        }
    }
}

/// A button that opens Settings, on `page` if one is named. Takes the place of `SettingsLink`,
/// which only opens a `Settings` scene.
struct SettingsButton<Label: View>: View {
    private let page: String?
    /// Built at once, so a caller can pass on a `label` closure it isn't allowed to keep.
    private let label: Label
    @Environment(\.openWindow) private var openWindow

    init(page: String? = nil, @ViewBuilder label: () -> Label) {
        self.page = page
        self.label = label()
    }

    var body: some View {
        Button {
            if let page { SettingsRouter.shared.requestedPage = page }
            openWindow(id: SettingsWindow<EmptyView>.id)
        } label: {
            label
        }
    }
}
