import FlowCore
import SwiftUI
import AppKit
import UserNotifications

/// Android's daily limit guard: counts the time videos play (Shorts included, which share the player),
/// pauses when the day's time is up and asks for the Time's up sheet.
@MainActor
@Observable
final class DailyLimitGuard {
    static let shared = DailyLimitGuard()

    var showsTimesUp = false
    @ObservationIgnored private var task: Task<Void, Never>?

    func start(_ player: PlayerController) {
        guard task == nil else { return }
        task = Task { [weak self, weak player] in
            let clock = ContinuousClock()
            var last = clock.now
            var wasPlaying = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let now = clock.now
                // A long gap is the Mac asleep, which played nothing.
                let played = min(now - last, .seconds(5))
                last = now
                guard let self, let player else { return }
                let playing = player.isPlaying
                defer { wasPlaying = playing }
                guard playing || wasPlaying, let event = DailyLimit.played(played) else { continue }
                switch event {
                case .warn:
                    Wellbeing.notify("daily-limit", title: "5 minutes left today", body: "Your daily limit is almost up.")
                case .reached:
                    guard playing else { continue }
                    player.pause()
                    self.showsTimesUp = true
                    if !NSApp.isActive {
                        Wellbeing.notify("daily-limit", title: "Time's up",
                                         body: "You reached your daily limit, so playback is paused.")
                    }
                }
            }
        }
    }
}

/// Wellbeing's notifications.
enum Wellbeing {
    static func requestPermission() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    static func notify(_ id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Android's Bedtime Reminder: one notification every day at the start time, app open or not.
    static func scheduleBedtime() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["bedtime"])
        let defaults = UserDefaults.profile
        guard defaults.bool(forKey: "bedtimeReminder") else { return }
        var time = DateComponents()
        time.hour = defaults.object(forKey: "bedtimeStartHour") as? Int ?? 23
        time.minute = defaults.object(forKey: "bedtimeStartMinute") as? Int ?? 0
        let content = UNMutableNotificationContent()
        content.title = "It's bedtime! 😴"
        content.body = "Time to wind down based on your schedule."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "bedtime", content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
    }
}

extension View {
    /// Starts the daily limit's count and shows Time's up over this window when it runs out.
    func wellbeing(_ player: PlayerController, tab: AppState) -> some View {
        modifier(WellbeingFollower(player: player, tab: tab))
    }
}

private struct WellbeingFollower: ViewModifier {
    let player: PlayerController
    let tab: AppState
    @Bindable private var limit = DailyLimitGuard.shared

    func body(content: Content) -> some View {
        content
            .task {
                Wellbeing.scheduleBedtime()
                limit.start(player)
            }
            // In the front window only, not once in each.
            .sheet(isPresented: Binding(
                get: { limit.showsTimesUp && AppTabs.shared.front === tab },
                set: { limit.showsTimesUp = $0 }
            )) { TimesUpView() }
    }
}

/// Android's Time's up page: today's time, Close, and Keep watching once the wait has passed.
struct TimesUpView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dailyLimitMinutes") private var minutes = 120
    @State private var secondsLeft = DailyLimit.waitSeconds

    var body: some View {
        let played = Int(DailyLimit.playedToday.components.seconds / 60)
        VStack(spacing: 16) {
            Image(systemName: "hourglass.bottomhalf.filled").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Time's up").font(.title.bold())
            Text("You watched \(DailyLimit.label(minutes: played)) today. Your daily limit is \(DailyLimit.label(minutes: minutes)).")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            Button(secondsLeft == 0 ? "Keep watching" : "Keep watching in \(secondsLeft) s") {
                DailyLimit.keepWatching()
                dismiss()
            }
            .disabled(secondsLeft > 0)
            Text("Keep watching adds 15 minutes.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(width: 380)
        .task {
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                secondsLeft -= 1
            }
        }
    }
}
