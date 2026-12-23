import AppKit
import UserNotifications

/// Android's "Break Reminder": a notification after the chosen time with Flow on screen (off by
/// default, every 30 minutes). Five minutes or more away counts as the break and starts over.
@MainActor
final class BreakReminder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BreakReminder()

    private var task: Task<Void, Never>?
    private var counted: Duration = .zero
    private var away: Duration = .zero
    private var countedFor = 0

    func start() {
        guard task == nil else { return }
        UNUserNotificationCenter.current().delegate = self
        task = Task { [weak self] in
            let step = Duration.seconds(15)
            while !Task.isCancelled {
                try? await Task.sleep(for: step)
                self?.tick(step)
            }
        }
    }

    private func tick(_ step: Duration) {
        let defaults = UserDefaults.standard
        let stored = defaults.integer(forKey: "breakFrequency")
        let minutes = defaults.bool(forKey: "breakReminder") ? (stored > 0 ? stored : 30) : 0
        // Turning it on, or changing how often, counts afresh.
        if minutes != countedFor {
            countedFor = minutes
            counted = .zero
            if minutes > 0 {
                Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
            }
        }
        guard minutes > 0 else { return }
        // "On screen": some part of one of the app's windows can be seen.
        guard NSApp.occlusionState.contains(.visible) else {
            away += step
            if away >= .seconds(5 * 60) { counted = .zero }
            return
        }
        away = .zero
        counted += step
        if counted >= .seconds(minutes * 60) {
            counted = .zero
            remind()
        }
    }

    private func remind() {
        let content = UNMutableNotificationContent()
        content.title = "Take a break! ☕"
        content.body = "You've been watching for a while."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "break", content: content, trigger: nil))
    }

    /// Without this, macOS shows nothing while Flow is the app in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
