import SwiftUI
import FlowCore

/// Android's sleep timer: its presets, a custom time, or the end of the video.
struct SleepTimerPanel: View {
    /// In a side panel the heading and width come from the panel.
    var inSidePanel = false
    @Environment(PlayerController.self) private var controller
    @AppStorage("sleepTimerCloseAppOnExpiry") private var closeApp = false
    @State private var minutes = 30.0
    /// The number is only a text field once clicked, so the pop-up doesn't open with the keyboard
    /// in it, where Space would no longer pause.
    @State private var typingMinutes = false
    @FocusState private var minutesFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !inSidePanel { Text("Sleep Timer").font(.headline) }
            if let timer = controller.sleepTimer {
                if let fireAt = timer.fireAt {
                    HStack(spacing: 6) {
                        Text("Stops in")
                        Text(timerInterval: Date()...max(fireAt, Date()), countsDown: true).monospacedDigit()
                    }
                } else {
                    Text("Stops at the end of this video")
                }
                if timer.closeApp { Text("App will close when timer ends").font(.caption).foregroundStyle(.secondary) }
                Button("Cancel Timer") { controller.cancelSleepTimer() }
            } else {
                HStack {
                    ForEach([10, 15, 30, 45, 60, 90], id: \.self) { preset in
                        if Int(minutes) == preset {
                            Button("\(preset)") { minutes = Double(preset) }.buttonStyle(.glassProminent)
                        } else {
                            Button("\(preset)") { minutes = Double(preset) }.buttonStyle(.glass)
                        }
                    }
                }
                HStack {
                    // No `step:`, which would draw a tick for every minute.
                    Slider(value: Binding(get: { minutes }, set: { minutes = $0.rounded() }), in: 5...120) {
                        Text("Minutes")
                    }
                    .labelsHidden()
                    Group {
                        if typingMinutes {
                            TextField("Custom time", value: $minutes, format: .number.precision(.fractionLength(0)))
                                .textFieldStyle(.plain)
                                .multilineTextAlignment(.center)
                                .focused($minutesFocused)
                                .onAppear { minutesFocused = true }
                                .onSubmit { typingMinutes = false }
                        } else {
                            Button("\(Int(minutes))") { typingMinutes = true }
                                .buttonStyle(.plain)
                                .hoverHelp("Type a custom time")
                        }
                    }
                    .monospacedDigit()
                    .frame(width: 52, height: 24)
                    .background(Color.primary.opacity(0.1), in: .capsule)
                    Text("min")
                }
                Toggle("Close app when timer ends", isOn: $closeApp)
                HStack {
                    Button("Start") {
                        controller.startSleepTimer(minutes: min(max(Int(minutes), 1), 1440), closeApp: closeApp)
                    }
                    .buttonStyle(.glassProminent)
                    Button("End of video") { controller.startSleepTimerAtEndOfVideo(closeApp: closeApp) }
                }
            }
        }
        .padding()
        .frame(width: inSidePanel ? nil : 320)
    }
}

/// Android's speed slider: 0.1× to 4×, finer around normal speed, with preset buttons.
struct SpeedSliderPanel: View {
    var inSidePanel = false
    @Environment(PlayerController.self) private var controller
    @AppStorage("customSpeedsEnabled") private var customSpeeds = false

    private var presets: [Float] {
        customSpeeds ? PlayerController.rateOptions.filter { $0 <= 4 } : [0.5, 0.75, 1, 1.25, 1.5, 2]
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(String(format: "%.2f×", controller.rate)).font(.title2.weight(.semibold).monospacedDigit())
            Slider(value: Binding(
                get: { Self.position(of: controller.rate) },
                set: { controller.chooseSpeed(Self.speed(at: $0)) }
            ), in: 0...1) { Text("Playback Speed") }
            .labelsHidden()
            HStack {
                ForEach(presets, id: \.self) { preset in
                    Button(preset.formatted()) { controller.chooseSpeed(preset) }
                }
            }
        }
        .padding()
        .frame(width: inSidePanel ? nil : 320)
    }

    /// The middle of the slider is 1×, and each half is squared so small changes are easy near it.
    static func speed(at position: Double) -> Float {
        let raw = position <= 0.5
            ? 0.1 + pow(position / 0.5, 2) * 0.9
            : 1 + pow((position - 0.5) / 0.5, 2) * 3
        return Float(min(max((raw / 0.05).rounded() * 0.05, 0.1), 4))
    }

    static func position(of speed: Float) -> Double {
        let clamped = Double(min(max(speed, 0.1), 4))
        return clamped <= 1 ? sqrt((clamped - 0.1) / 0.9) * 0.5 : 0.5 + sqrt((clamped - 1) / 3) * 0.5
    }
}

/// "Up next" with the seconds left, and Cancel, Restart and Play now.
struct AutoplayCountdownView: View {
    let countdown: AutoplayCountdown
    @Environment(PlayerController.self) private var controller

    var body: some View {
        VStack(spacing: 12) {
            Text("Up next · \(countdown.remaining)").font(.headline.monospacedDigit())
            AsyncImage(url: countdown.next.thumbnailURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 192, height: 108)
            .thumbnailShape(Design.rowThumbnailRadius)
            VStack(spacing: 2) {
                Text(countdown.next.title).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                Text(countdown.next.channelName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            ProgressView(value: Double(countdown.total - countdown.remaining), total: Double(countdown.total))
            HStack {
                Button("Cancel") { controller.cancelCountdown() }
                Button("Restart") { controller.restartFromCountdown() }
                Button("Play now") { controller.skipCountdown() }.buttonStyle(.glassProminent)
            }
            .buttonStyle(.glass)
        }
        .frame(width: 260)
        .padding(18)
        .glassBackground(in: .rect(cornerRadius: Design.panelRadius, style: .continuous))
    }
}
