import AppKit
import SwiftUI

/// How the equalizer writes its numbers, as Android does.
enum EqualizerText {
    static func signed(_ value: Double, decimals: Int = 1) -> String {
        let size = abs(value).formatted(.number.precision(.fractionLength(decimals)).grouping(.never))
        if !size.contains(where: { "123456789".contains($0) }) { return size }
        return (value > 0 ? "+" : "−") + size
    }

    static func gain(_ db: Double) -> String { "\(signed(db)) dB" }

    /// 910 Hz, 3 kHz, 3.6 kHz.
    static func frequency(_ hz: Double) -> String {
        hz >= 1_000 ? "\((hz / 1_000).formatted(.number.precision(.fractionLength(0...1)))) kHz"
            : "\(Int(hz.rounded())) Hz"
    }

    static let filterTypes = [
        ("PEAK", "Peak"), ("LOW_SHELF", "Low shelf"), ("HIGH_SHELF", "High shelf"),
        ("LOW_PASS", "Low pass"), ("HIGH_PASS", "High pass"),
    ]

    static func type(_ name: String) -> String { filterTypes.first { $0.0 == name }?.1 ?? name }

    /// What a person typed: a comma or a point as the decimal mark, a true or hyphen minus.
    static func typed(_ text: String) -> Double? {
        let plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(plain), value.isFinite else { return nil }
        return value
    }
}

struct EqualizerBassSlider: View {
    let value: Double
    let set: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Bass boost")
                Spacer()
                Text(value > 0 ? EqualizerText.gain(value) : "Off").foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: Binding(get: { value }, set: { set($0.rounded()) }), in: 0...15)
                .accessibilityLabel("Bass boost")
        }
    }
}

/// A value you can type exactly, nudge with − and +, or sweep with the slider underneath.
struct EqualizerValueField<Track: View>: View {
    let label: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let rangeText: String
    let decimals: Int
    var suffix = ""
    let set: (Double) -> Void
    @ViewBuilder let track: Track

    @State private var text = ""
    @FocusState private var isTyping: Bool

    private var written: String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.never))
    }

    private var isWrong: Bool { EqualizerText.typed(text).map { !range.contains($0) } ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.subheadline.weight(.medium))
                Spacer()
                Text(rangeText).font(.caption).foregroundStyle(isWrong && !text.isEmpty ? .red : .secondary)
            }
            HStack(spacing: 8) {
                IconButton("Decrease \(label.lowercased())", systemImage: "minus") { nudge(-step) }
                    .disabled(value <= range.lowerBound)
                TextField(label, text: $text)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .foregroundStyle(isWrong ? .red : .primary)
                    .focused($isTyping)
                    .onSubmit { commit(); isTyping = false }
                if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
                IconButton("Increase \(label.lowercased())", systemImage: "plus") { nudge(step) }
                    .disabled(value >= range.upperBound)
            }
            // Holding a stepper repeats it.
            .buttonRepeatBehavior(.enabled)
            track
        }
        .onAppear { text = written }
        .onChange(of: value) { text = written }
        .onChange(of: isTyping) { if !isTyping { commit() } }
    }

    private func nudge(_ by: Double) {
        set(min(max(value + by, range.lowerBound), range.upperBound))
    }

    private func commit() {
        if let typed = EqualizerText.typed(text), range.contains(typed), text != written { set(typed) }
        text = written
    }
}

/// One of the ten graphic bands: the system's upright slider, filled from the middle.
struct EqualizerBandSlider: NSViewRepresentable {
    let value: Double
    let label: String
    let set: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: -12, maxValue: 12,
                              target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        slider.isVertical = true
        slider.neutralValue = 0
        slider.isContinuous = true
        slider.setAccessibilityLabel(label)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.set = set
        slider.isEnabled = context.environment.isEnabled
        if abs(slider.doubleValue - value) > 0.01 { slider.doubleValue = value }
    }

    final class Coordinator: NSObject {
        var set: (Double) -> Void = { _ in }

        @MainActor @objc func moved(_ slider: NSSlider) {
            // Android's half-decibel steps.
            let snapped = (slider.doubleValue * 2).rounded() / 2
            slider.doubleValue = snapped
            set(snapped)
        }
    }
}
