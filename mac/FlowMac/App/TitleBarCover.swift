import AppKit

/// The window has one title bar, and a video laid over the pages belongs to none of their
/// navigation stacks. While it's up, this puts away what the page underneath has there (its
/// buttons, search field, Back button, title) and shows the video's title, then gives it all back.
@MainActor
final class TitleBarCover {
    nonisolated init() {}

    weak var window: NSWindow?
    /// The video's title.
    var title = "" { didSet { apply() } }

    private var isCovering = false
    /// What was in the title bar when the video opened.
    private var before: Set<NSToolbarItem.Identifier> = []
    /// What the video's page added: everything else is put away.
    private var own: Set<NSToolbarItem.Identifier>?
    private var putAway: [NSToolbarItem] = []
    /// The title and subtitle SwiftUI last asked for, for the page underneath.
    private var underneath = (title: "", subtitle: "")
    private var observer: NSObjectProtocol?
    private var titleWatches: [NSKeyValueObservation] = []
    private var opening = 0

    /// Call before the video's page is made, while the title bar is still only the page's.
    func cover() {
        guard !isCovering, let window else { return }
        isCovering = true
        // Not the last video's own buttons, which may still be there.
        before = Set(window.toolbar?.items.map(\.itemIdentifier) ?? []).subtracting(own ?? [])
        own = nil
        underneath = (window.title, window.subtitle)
        opening += 1
        let attempt = opening
        // SwiftUI rewrites the title bar whenever the page underneath changes.
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: window, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.apply() } }
        // A new title doesn't always come with a window update, so watch for it too.
        let again: () -> Void = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } }
        }
        titleWatches = [window.observe(\.title) { _, _ in again() },
                        window.observe(\.subtitle) { _, _ in again() }]
        Task {
            // By now the video's page has its own buttons in.
            try? await Task.sleep(for: .milliseconds(100))
            guard isCovering, attempt == opening, let items = window.toolbar?.items else { return }
            own = Set(items.map(\.itemIdentifier)).subtracting(before)
            apply()
        }
    }

    func uncover() {
        guard isCovering else { return }
        isCovering = false
        opening += 1
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        titleWatches = []
        putAway.forEach { $0.isHidden = false }
        putAway = []
        window?.title = underneath.title
        window?.subtitle = underneath.subtitle
    }

    private func apply() {
        guard isCovering, let window else { return }
        for item in window.toolbar?.items ?? [] where !item.isHidden && belongsUnderneath(item.itemIdentifier) {
            item.isHidden = true
            putAway.append(item)
        }
        if window.title != title {
            underneath.title = window.title
            window.title = title
        }
        if !window.subtitle.isEmpty {
            underneath.subtitle = window.subtitle
            window.subtitle = ""
        }
    }

    private func belongsUnderneath(_ identifier: NSToolbarItem.Identifier) -> Bool {
        let name = identifier.rawValue.lowercased()
        // The sidebar's button and divider stay.
        if name.contains("sidebar") || name.contains("separator") { return false }
        guard let own else { return before.contains(identifier) }
        return !own.contains(identifier)
    }
}
