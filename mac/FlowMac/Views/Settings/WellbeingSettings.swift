import SwiftUI

extension SettingsPage {
    static let wellbeing = SettingsPage(
        id: "wellbeing", title: "Wellbeing", symbol: "figure.mind.and.body",
        settings: [
            WellbeingSettings.bedtime, WellbeingSettings.bedtimeStart, WellbeingSettings.bedtimeEnd,
            WellbeingSettings.breakReminder, WellbeingSettings.breakFrequency,
            WellbeingSettings.dailyLimit, WellbeingSettings.dailyLimitTime,
        ]
    ) { WellbeingSettings() }
}

struct WellbeingSettings: View {
    static let bedtime = SettingInfo("Bedtime Reminder", "Get notified when it's time to sleep")
    static let bedtimeStart = SettingInfo("Bedtime Start", "A notification will be sent at start time.")
    static let bedtimeEnd = SettingInfo("Wake Up Time")
    static let breakReminder = SettingInfo("Break Reminder", "Take regular breaks while watching")
    static let breakFrequency = SettingInfo("Break frequency")
    static let dailyLimit = SettingInfo("Daily limit", "Pause videos after a set time each day", keywords: ["screen time"])
    static let dailyLimitTime = SettingInfo("Limit", "How long videos can play each day", keywords: ["daily limit"])

    @AppStorage("bedtimeReminder") private var remindsBedtime = false
    @AppStorage("bedtimeStartHour") private var startHour = 23
    @AppStorage("bedtimeStartMinute") private var startMinute = 0
    @AppStorage("bedtimeEndHour") private var endHour = 7
    @AppStorage("bedtimeEndMinute") private var endMinute = 0
    @AppStorage("breakReminder") private var reminder = false
    @AppStorage("breakFrequency") private var frequency = 30
    @AppStorage("dailyLimit") private var limited = false
    @AppStorage("dailyLimitMinutes") private var limitMinutes = 120
    /// A looser limit, waiting out Android's pause because today's already ran out.
    @State private var pending: PendingLimit?

    var body: some View {
        Form {
            Section {
                SettingToggle(Self.bedtime, isOn: $remindsBedtime)
                    .onChange(of: remindsBedtime) {
                        if remindsBedtime { Wellbeing.requestPermission() }
                        Wellbeing.scheduleBedtime()
                    }
                if remindsBedtime {
                    time(Self.bedtimeStart, hour: $startHour, minute: $startMinute)
                    time(Self.bedtimeEnd, hour: $endHour, minute: $endMinute)
                }
            }
            Section {
                SettingToggle(Self.breakReminder, isOn: $reminder)
                SettingPicker(Self.breakFrequency, selection: $frequency) {
                    ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("Every \($0) minutes").tag($0) }
                }
                .disabled(!reminder)
            }
            Section {
                SettingToggle(Self.dailyLimit, isOn: Binding(
                    get: { limited }, set: { change(enabled: $0, minutes: limitMinutes) }))
                if limited {
                    SettingPicker(Self.dailyLimitTime, selection: Binding(
                        get: { limitMinutes }, set: { change(enabled: true, minutes: $0) })) {
                        ForEach(DailyLimit.minuteChoices, id: \.self) { Text(DailyLimit.label(minutes: $0)).tag($0) }
                    }
                }
            } footer: {
                Text("Counts the time videos play, Shorts, picture-in-picture and background play included.")
            }
        }
        .sheet(item: $pending) { change in
            LimitWaitView { apply(change) }
        }
    }

    private struct PendingLimit: Identifiable {
        let id = UUID()
        let enabled: Bool
        let minutes: Int
    }

    private func change(enabled: Bool, minutes: Int) {
        let next = PendingLimit(enabled: enabled, minutes: minutes)
        if DailyLimit.changeNeedsWait(enabled: enabled, minutes: minutes) {
            pending = next
        } else {
            apply(next)
        }
    }

    private func apply(_ change: PendingLimit) {
        if change.enabled && !limited { Wellbeing.requestPermission() }
        limited = change.enabled
        limitMinutes = change.minutes
    }

    private func time(_ info: SettingInfo, hour: Binding<Int>, minute: Binding<Int>) -> some View {
        DatePicker(selection: Binding(
            get: { Calendar.current.date(from: DateComponents(hour: hour.wrappedValue, minute: minute.wrappedValue)) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                hour.wrappedValue = parts.hour ?? 0
                minute.wrappedValue = parts.minute ?? 0
                Wellbeing.scheduleBedtime()
            }
        ), displayedComponents: .hourAndMinute) { SettingLabel(info) }
            .id(info.title)
    }
}

/// Holds a change to a limit already used up today until its wait has passed.
private struct LimitWaitView: View {
    let confirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var secondsLeft = DailyLimit.waitSeconds

    var body: some View {
        VStack(spacing: 14) {
            Text("Change your limit?").font(.headline)
            Text("Your limit already ran out today, so changing it takes a short wait.")
                .multilineTextAlignment(.center)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Button(secondsLeft == 0 ? "Change" : "Wait \(secondsLeft) s") {
                    confirm()
                    dismiss()
                }
                .disabled(secondsLeft > 0)
            }
        }
        .padding(24)
        .frame(width: 340)
        .task {
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                secondsLeft -= 1
            }
        }
    }
}
