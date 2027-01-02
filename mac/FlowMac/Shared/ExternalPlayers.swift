import AppKit
import FlowShared
import UniformTypeIdentifiers

/// Android's "Open in another player": hands the video to an app such as VLC, IINA or QuickTime
/// Player. The shared engine serves it to that app from this Mac (FlowExternalPlayer).
@MainActor
enum ExternalPlayers {
    struct App {
        let name: String
        let url: URL
    }

    /// The installed apps that open films, except this one.
    static func installed() -> [App] {
        let own = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.urlsForApplications(toOpen: UTType.mpeg4Movie)
            .filter { Bundle(url: $0)?.bundleIdentifier != own }
            .prefix(4)
            .map { App(name: FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""), url: $0) }
    }

    /// Pauses here once the other app has the video. It starts from the beginning: Mac players take
    /// no start time with a link.
    static func open(_ videoId: String, in app: App, controller: PlayerController) {
        Task {
            let found = try? await FlowExternalPlayer.shared.url(
                videoId: videoId, audioTrackId: controller.audioTrackID ?? "",
                stableVolume: UserDefaults.standard.bool(forKey: "videoStableVolume"))
            guard let found, let link = URL(string: found) else {
                controller.announce("This video can't be opened in another player")
                return
            }
            controller.pause()
            do {
                _ = try await NSWorkspace.shared.open([link], withApplicationAt: app.url,
                                                      configuration: NSWorkspace.OpenConfiguration())
            } catch {
                controller.announce("\(app.name) couldn't open this video")
            }
        }
    }
}
