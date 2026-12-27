import AppKit
import AVFoundation
import SwiftUI
import os

/// The video's full screen, in a window of its own. The window it came from is never resized,
/// taken full screen or re-themed, so there's nothing there to lay out during the move or to put
/// back after it.
///
/// Only a bare picture of the player moves: the controls are added once it has arrived and are
/// taken away before it leaves. From a normal window the screen's window goes into its own Space,
/// as other players do, with our animation in place of macOS's. From a window that's already full
/// screen it lies over that window in the same Space, so macOS has no transition to draw.
@MainActor
final class PlayerScreen: NSObject, NSWindowDelegate, NSToolbarDelegate {
    /// The full screen page with the app's environment, set by the app at launch. Given the
    /// state of the tab whose video it shows.
    static var content: ((AppState) -> AnyView)?

    /// The title and channel beside the window buttons, likewise.
    static var title: ((AppState) -> AnyView)?

    /// Set before `open`.
    weak var tab: AppState?

    /// `log show --predicate 'category == "fullscreen"' --last 1h` after a failure.
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen")
    private static let duration: TimeInterval = 0.4

    private var screenWindow: NSWindow?
    private weak var source: NSWindow?
    private var picture: PlayerLayerView?
    private var controls: NSView?
    private var titleView: NSView?
    private var onClosed: (() -> Void)?
    private var ownSpace = false
    private var isArriving = false
    private var isLeaving = false
    private var closeAsked = false

    nonisolated override init() { super.init() }

    /// False if it can't open: the last one is still on its way out.
    func open(from source: NSWindow, onClosed: @escaping () -> Void) -> Bool {
        guard screenWindow == nil, let screen = source.screen else { return false }
        let surface = Self.surface(in: source)
        let start = surface.map(Self.screenRect) ?? Self.middle(of: source)
        self.source = source
        self.onClosed = onClosed
        ownSpace = !source.styleMask.contains(.fullScreen)
        isArriving = true
        isLeaving = false
        closeAsked = false

        // Lying over a full screen window it has no frame at all: square corners to the screen's
        // edges, and no window buttons, which could only mislead there.
        let framed: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        let window = FreeWindow(contentRect: start, styleMask: ownSpace ? framed : .borderless,
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.backgroundColor = .black
        window.hasShadow = ownSpace
        // Dark for as long as it exists, so nothing has to be switched back.
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = ownSpace ? [.fullScreenPrimary] : [.fullScreenAuxiliary]
        window.delegate = self
        let content = NSView(frame: CGRect(origin: .zero, size: start.size))
        let picture = PlayerLayerView(frame: content.bounds)
        picture.autoresizingMask = [.width, .height]
        picture.playerLayer.player = surface?.playerLayer.player
        content.addSubview(picture)
        window.contentView = content
        window.setFrame(start, display: true)
        screenWindow = window
        self.picture = picture

        // Invisible until it has a frame to show, or it would flash black.
        window.alphaValue = 0
        if ownSpace {
            window.makeKeyAndOrderFront(nil)
        } else {
            source.addChildWindow(window, ordered: .above)
            window.makeKey()
        }
        Self.log.notice("player screen opening, own space \(self.ownSpace), picture \(surface != nil)")

        Task { @MainActor in
            if surface != nil { await Self.wait(seconds: 0.4) { picture.playerLayer.isReadyForDisplay } }
            guard self.screenWindow === window else { return }
            window.alphaValue = 1
            if ownSpace {
                window.toggleFullScreen(nil)
            } else {
                move(window, to: Self.fullFrame(on: screen), duration: Self.motion) { [weak self] in
                    self?.arrived()
                }
            }
        }
        return true
    }

    func close() {
        guard let window = screenWindow else { return }
        guard !isArriving else { return closeAsked = true }
        guard !isLeaving else { return }
        leave()
        if ownSpace, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        } else {
            move(window, to: target, duration: Self.motion) { [weak self] in self?.finish() }
        }
    }

    func bringForward() {
        screenWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Arriving and leaving

    /// The picture is in place: the controls go on top of it.
    private func arrived() {
        guard let window = screenWindow, let content = window.contentView else { return }
        isArriving = false
        if closeAsked { return close() }
        tab?.videoIsInPlayerScreen = true
        guard let tab, let root = Self.content?(tab) else { return Self.log.error("player screen has no content") }
        // In a Space of its own the green button leaves full screen, so there's no second one.
        let host = NSHostingView(rootView: root.environment(\.needsExitButton, !ownSpace))
        host.sizingOptions = []
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        // Its own picture takes a moment; ours shows until then.
        host.alphaValue = 0
        content.addSubview(host)
        controls = host
        // Only now, so no bar rides along on the way in. A real toolbar of AppKit's own: with one,
        // macOS draws its current window buttons and moves the bar down with the menu bar.
        if ownSpace {
            let toolbar = NSToolbar(identifier: "playerScreen")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            toolbar.allowsUserCustomization = false
            window.toolbarStyle = .unified
            window.toolbar = toolbar
            showTitle(on: window)
        }
        Task { @MainActor in
            await Self.wait(seconds: 1) { Self.surface(under: host)?.playerLayer.isReadyForDisplay == true }
            host.alphaValue = 1
            // Twice, as the toolbar's window can come and go after arriving.
            for seconds in [1.0, 4.0] {
                try? await Task.sleep(for: .seconds(seconds))
                guard self.screenWindow === window else { return }
                report(window)
            }
        }
    }

    /// The full screen title has gone missing three times with nothing to say why: what is on the
    /// screen, and over what. To be taken out once that's known.
    private func report(_ window: NSWindow) {
        for (order, other) in NSApp.orderedWindows.enumerated() where other.isVisible {
            Self.log.notice("""
                window \(order) \(other.className, privacy: .public) \(NSStringFromRect(other.frame), privacy: .public) \
                level \(other.level.rawValue) alpha \(other.alphaValue) opaque \(other.isOpaque) \
                active space \(other.isOnActiveSpace) player \(other === window)
                """)
        }
        let bars = NSApp.windows.filter { $0.isVisible && $0.className.contains("ToolbarFullScreen") }
        for shown in [window] + bars {
            guard let root = shown.contentView?.superview ?? shown.contentView else { continue }
            report(root, of: shown.className, depth: 0)
        }
    }

    private func report(_ view: NSView, of window: String, depth: Int) {
        let fill = view.layer?.backgroundColor?.alpha ?? 0
        Self.log.notice("""
            view in \(window, privacy: .public) \(depth) \(view.className, privacy: .public) \
            \(NSStringFromRect(view.convert(view.bounds, to: nil)), privacy: .public) \
            hidden \(view.isHidden) alpha \(view.alphaValue) fill \(fill)
            """)
        // The SwiftUI page's own insides are not the question.
        guard depth < 6, view !== controls else { return }
        for child in view.subviews { report(child, of: window, depth: depth + 1) }
    }

    /// Down to the bare picture again.
    private func leave() {
        isLeaving = true
        screenWindow?.toolbar = nil
        // The page takes its video back while this window still covers it.
        tab?.videoIsInPlayerScreen = false
        // Joined to the player afresh, as the controls' picture was the newer one.
        if let layer = picture?.playerLayer, let player = layer.player {
            layer.player = nil
            layer.player = player
        }
        controls?.removeFromSuperview()
        controls = nil
        titleView?.removeFromSuperview()
        titleView = nil
    }

    /// The title goes in with the window buttons. In full screen macOS keeps them in a window of
    /// its own that lies over the top of this one, so anything drawn there on the page is covered;
    /// and a title given to the toolbar as an item was laid out below that window, out of sight.
    private func showTitle(on window: NSWindow) {
        guard let tab, let root = Self.title?(tab) else { return Self.log.error("player screen has no title") }
        let title = NSHostingView(rootView: root)
        title.translatesAutoresizingMaskIntoConstraints = false
        title.appearance = NSAppearance(named: .darkAqua)
        titleView = title
        Task { @MainActor in
            var leading: NSLayoutConstraint?
            // The buttons change windows after arriving, AppKit can rebuild their bar, and they
            // come and go with the menu bar with nothing to say when.
            while self.screenWindow === window, self.titleView === title {
                if let button = window.standardWindowButton(.zoomButton), let bar = button.superview {
                    // Where the title stands: past the buttons while they show, at the edge without.
                    let place = Self.isShowing(button) ? button.frame.maxX + 18 : 20
                    if title.superview !== bar {
                        title.removeFromSuperview()
                        bar.addSubview(title)
                        let edge = title.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: place)
                        NSLayoutConstraint.activate([
                            edge, title.centerYAnchor.constraint(equalTo: button.centerYAnchor),
                        ])
                        leading = edge
                        Self.log.notice("title put in \(bar.window?.className ?? "no window", privacy: .public)")
                    } else if let leading, leading.constant != place {
                        // The form with a completion handler: the bare one is the async one here.
                        NSAnimationContext.runAnimationGroup({ context in
                            context.duration = Self.motion == 0 ? 0 : 0.25
                            leading.animator().constant = place
                        }, completionHandler: nil)
                    }
                    if let around = bar.window, around !== window { Self.clear(around) }
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private static func isShowing(_ view: NSView) -> Bool {
        sequence(first: view, next: \.superview).allSatisfy { !$0.isHidden && $0.alphaValue > 0.05 }
    }

    /// The window holding the buttons paints a solid strip across the video. Its own views for that
    /// are hidden by `FullScreenTitleBar`; this takes away the window's paint and the scroll edge
    /// shade. Neither holds the buttons or the title.
    private static func clear(_ bar: NSWindow) {
        if bar.isOpaque || bar.backgroundColor != .clear {
            log.notice("title bar window was opaque \(bar.isOpaque), colour \(bar.backgroundColor.description, privacy: .public)")
            bar.isOpaque = false
            bar.backgroundColor = .clear
        }
        bar.titlebarAppearsTransparent = true
        var views = [bar.contentView?.superview ?? bar.contentView].compactMap { $0 }
        while let view = views.popLast() {
            if view.className == "NSScrollPocket" {
                view.isHidden = true
            } else {
                views.append(contentsOf: view.subviews)
            }
        }
    }

    private func finish() {
        guard let window = screenWindow else { return }
        screenWindow = nil
        tab?.videoIsInPlayerScreen = false
        picture?.playerLayer.player = nil
        picture = nil
        controls = nil
        window.delegate = nil
        source?.removeChildWindow(window)
        window.orderOut(nil)
        source?.makeKeyAndOrderFront(nil)
        closed()
        Self.log.notice("player screen closed")
    }

    private func closed() {
        let report = onClosed
        onClosed = nil
        report?()
    }

    /// The video's place on the page it came from.
    private var target: CGRect {
        guard let source else { return .zero }
        return Self.surface(in: source).map(Self.screenRect) ?? Self.middle(of: source)
    }

    private static var motion: TimeInterval {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
    }

    private func move(_ window: NSWindow, to frame: CGRect, duration: TimeInterval, then: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        } completionHandler: {
            MainActor.assumeIsolated { then() }
        }
    }

    // MARK: NSToolbarDelegate

    // Nothing in it but space: the title is drawn with the player's controls.
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace] }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace] }

    // MARK: NSWindowDelegate

    func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? { [window] }

    func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
        guard let screen = window.screen ?? source?.screen else { return }
        move(window, to: Self.fullFrame(on: screen), duration: Self.motion == 0 ? 0 : duration) {}
    }

    func windowDidEnterFullScreen(_ notification: Notification) { arrived() }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        Self.log.error("player screen never went full screen")
        finish()
    }

    func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? { [window] }

    func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) {
        window.styleMask.remove(.fullScreen)
        move(window, to: target, duration: Self.motion == 0 ? 0 : duration) {}
    }

    /// Also reached by the green button and ⌃⌘F, which don't come through `close`.
    func windowWillExitFullScreen(_ notification: Notification) {
        guard !isLeaving else { return }
        leave()
        closed()
    }

    func windowDidExitFullScreen(_ notification: Notification) { finish() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        closed()
        close()
        return false
    }

    // MARK: Where things are

    /// The window showing the app, which a pop-up with the keyboard is not.
    static func appWindow() -> NSWindow? {
        let preferred = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 }
        return (preferred + NSApp.windows).first { $0.toolbar != nil && $0.isVisible }
            ?? preferred.first
    }

    /// A full screen window's place. A screen with a notch keeps the top strip out of it.
    private static func fullFrame(on screen: NSScreen) -> CGRect {
        var frame = screen.frame
        frame.size.height -= screen.safeAreaInsets.top
        return frame
    }

    private static func middle(of window: NSWindow) -> CGRect {
        window.frame.insetBy(dx: window.frame.width / 4, dy: window.frame.height / 4)
    }

    private static func surface(in window: NSWindow) -> PlayerLayerView? {
        window.contentView.flatMap(surface(under:))
    }

    /// The biggest picture of the player showing under a view.
    private static func surface(under view: NSView) -> PlayerLayerView? {
        func all(in view: NSView) -> [PlayerLayerView] {
            if view.isHidden { return [] }
            if let surface = view as? PlayerLayerView { return [surface] }
            return view.subviews.flatMap(all)
        }
        func area(_ view: NSView) -> CGFloat { view.visibleRect.width * view.visibleRect.height }
        return all(in: view)
            .filter { $0.playerLayer.player != nil && area($0) > 0 }
            .max { area($0) < area($1) }
    }

    /// Where the picture itself is on the screen, black bars left out.
    private static func screenRect(of surface: PlayerLayerView) -> CGRect {
        let layer = surface.playerLayer
        let video = layer.videoGravity == .resizeAspect && !layer.videoRect.isEmpty
        let rect = video ? layer.videoRect : surface.bounds
        guard let window = surface.window else { return .zero }
        return window.convertToScreen(surface.convert(rect, to: nil))
    }

    /// Looks again every few hundredths of a second, giving up after `seconds`.
    private static func wait(seconds: TimeInterval, until done: () -> Bool) async {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// AppKit keeps a titled window under the menu bar, which this one has to cover.
    private final class FreeWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

        // A window with no frame takes neither the keyboard nor ⌘W unless told to.
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if !styleMask.contains(.titled), event.charactersIgnoringModifiers == "w",
               event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
                _ = delegate?.windowShouldClose?(self)
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
    }
}
