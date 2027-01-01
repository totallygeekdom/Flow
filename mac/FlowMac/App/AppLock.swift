import SwiftUI
import AppKit
import LocalAuthentication

/// Android's App lock: ask for this Mac's unlock (Touch ID or password) to see Flow again.
///
/// "Off the screen" means Flow hidden, its windows minimised, the screen asleep or the Mac locked.
/// Switching to another app leaves Flow on screen, so it doesn't count.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    private(set) var locked = UserDefaults.standard.bool(forKey: "app_lock_enabled")
    @ObservationIgnored private var leftAt: ContinuousClock.Instant?
    @ObservationIgnored private var asking = false

    private init() {
        let app = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        observe(app, NSApplication.didHideNotification) { $0.left() }
        observe(app, NSApplication.didUnhideNotification) { $0.returned() }
        observe(app, NSApplication.didBecomeActiveNotification) { $0.returned() }
        observe(app, NSWindow.didMiniaturizeNotification) { lock in
            if NSApp.windows.allSatisfy({ !$0.isVisible || $0.isMiniaturized }) { lock.left() }
        }
        observe(app, NSWindow.didDeminiaturizeNotification) { $0.returned() }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.left() }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.returned() }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.left() }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")) { $0.returned() }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ action: @escaping @MainActor (AppLock) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }

    /// Only the first leave counts, so a later one doesn't restart the wait.
    private func left() {
        if leftAt == nil { leftAt = ContinuousClock().now }
    }

    private func returned() {
        guard let from = leftAt else { return }
        leftAt = nil
        let delay = UserDefaults.standard.integer(forKey: "app_lock_delay_minutes")
        if UserDefaults.standard.bool(forKey: "app_lock_enabled"), ContinuousClock().now - from >= .seconds(delay * 60) {
            locked = true
        }
    }

    func unlock() {
        Task {
            if await authenticate("unlock Flow") {
                leftAt = nil
                locked = false
            }
        }
    }

    /// The Mac's own unlock sheet. False when cancelled, or while one is already up.
    func authenticate(_ reason: String) async -> Bool {
        guard !asking else { return false }
        asking = true
        defer { asking = false }
        let context = LAContext()
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

extension View {
    /// Covers a window while Flow is locked.
    func appLockable() -> some View { modifier(AppLockCover()) }
}

private struct AppLockCover: ViewModifier {
    @State private var lock = AppLock.shared

    func body(content: Content) -> some View {
        content
            .disabled(lock.locked)
            .accessibilityHidden(lock.locked)
            .toolbar(lock.locked ? .hidden : .automatic, for: .windowToolbar)
            .overlay {
                if lock.locked {
                    VStack(spacing: 12) {
                        Image(systemName: "lock.fill").font(.largeTitle)
                        Text("Flow is locked").font(.title2.bold())
                        Text("Use Touch ID or your password to open it").foregroundStyle(.secondary)
                        Button("Unlock") { lock.unlock() }
                            .keyboardShortcut(.defaultAction)
                            .emptyStateButton()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
    }
}
