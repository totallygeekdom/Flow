import SwiftUI

/// Android's equalizer: presets, ten graphic bands or your own filters, bass boost and preamp.
/// Shown in the player's side panel and from Settings.
struct EqualizerView: View {
    private var effects: AudioEffects { .shared }
    private var equalizer: EqualizerSnapshot { effects.equalizer }
    @State private var newName = ""
    @State private var naming = false

    private static let filterTypes = [
        ("PEAK", "Peak"), ("LOW_SHELF", "Low shelf"), ("HIGH_SHELF", "High shelf"),
        ("LOW_PASS", "Low pass"), ("HIGH_PASS", "High pass"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Equalizer", isOn: Binding(
                get: { equalizer.enabled },
                set: { on in effects.change { CoreEqualizer.setEnabled($0, on) } }
            ))
            .toggleStyle(.switch)

            Group {
                Picker("Mode", selection: Binding(
                    get: { equalizer.graphic },
                    set: { on in effects.change { CoreEqualizer.setGraphic($0, on) } }
                )) {
                    Text("Parametric").tag(false)
                    Text("Graphic").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                presetRow

                if equalizer.graphic { graphicBands } else { filterBands }

                Divider()
                slider("Bass boost", value: equalizer.bassBoost, range: 0...15) { db in
                    effects.change { CoreEqualizer.setBassBoost($0, db) }
                }
                Toggle("Automatic preamp", isOn: Binding(
                    get: { equalizer.autoPreamp },
                    set: { on in effects.change { CoreEqualizer.setAutoPreamp($0, on) } }
                ))
                .tooltip("Turn the sound down by as much as the boost, so it can't clip")
                slider("Preamp", value: equalizer.preamp, range: -24...24) { db in
                    effects.change { CoreEqualizer.setPreamp($0, db) }
                }
                .disabled(equalizer.autoPreamp)
            }
            .disabled(!equalizer.enabled)
        }
        .controlSize(.small)
        .onAppear { effects.reload() }
        .alert("Save preset", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { effects.change { CoreEqualizer.saveAs($0, name: name) } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var presetRow: some View {
        let chosen = equalizer.presets.first { $0.id == equalizer.presetID }
        HStack {
            Picker("Preset", selection: Binding(
                get: { equalizer.presetID ?? "" },
                set: { id in effects.change { CoreEqualizer.selectPreset($0, id) } }
            )) {
                if chosen == nil { Text("My curve").tag(equalizer.presetID ?? "") }
                ForEach(equalizer.presets) { Text($0.name).tag($0.id) }
            }
            Menu {
                Button("Reset Changes") { effects.change { CoreEqualizer.revert($0) } }
                    .disabled(!equalizer.edited)
                Button("Save") { effects.change { CoreEqualizer.save($0) } }
                    .disabled(!equalizer.canSave)
                Button("Save as New Preset…") {
                    newName = ""
                    naming = true
                }
                if let chosen, chosen.isYours {
                    Divider()
                    Button("Delete “\(chosen.name)”", role: .destructive) {
                        effects.change { CoreEqualizer.deletePreset($0, chosen.id) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .tooltip("Preset options")
        }
    }

    private var graphicBands: some View {
        ForEach(Array(equalizer.bands.enumerated()), id: \.offset) { index, band in
            slider(hertz(band.frequency), value: band.gain, range: -12...12) { gain in
                effects.change { CoreEqualizer.setGraphicGain($0, index, (gain * 2).rounded() / 2) }
            }
        }
    }

    private var filterBands: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(equalizer.bands.enumerated()), id: \.offset) { index, band in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Toggle("Filter \(index + 1)", isOn: edit(index, band, \.isOn))
                            .toggleStyle(.checkbox)
                        Spacer()
                        Picker("Type", selection: edit(index, band, \.type)) {
                            ForEach(Self.filterTypes, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button {
                            effects.change { CoreEqualizer.removeBand($0, index) }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .tooltip("Remove this filter")
                    }
                    // Frequency moves along a logarithmic track, as on Android.
                    slider(hertz(band.frequency), value: log10(band.frequency), range: log10(20)...log10(20_000),
                           shows: false) { position in
                        set(index, band, \.frequency, pow(10, position).rounded())
                    }
                    if ["PEAK", "LOW_SHELF", "HIGH_SHELF"].contains(band.type) {
                        slider("Gain", value: band.gain, range: -24...24) { set(index, band, \.gain, ($0 * 10).rounded() / 10) }
                    }
                    slider("Q", value: band.q, range: 0.1...20, unit: "") { set(index, band, \.q, ($0 * 100).rounded() / 100) }
                }
            }
            Button("Add Filter") { effects.change { CoreEqualizer.addBand($0) } }
                .disabled(equalizer.bands.count >= 20)
        }
    }

    private func set<Value>(_ index: Int, _ band: EqualizerSnapshot.Band,
                            _ path: WritableKeyPath<EqualizerSnapshot.Band, Value>, _ value: Value) {
        var changed = band
        changed[keyPath: path] = value
        effects.change { CoreEqualizer.setBand($0, index, changed) }
    }

    private func edit<Value>(_ index: Int, _ band: EqualizerSnapshot.Band,
                             _ path: WritableKeyPath<EqualizerSnapshot.Band, Value>) -> Binding<Value> {
        Binding(get: { band[keyPath: path] }, set: { set(index, band, path, $0) })
    }

    private func hertz(_ frequency: Double) -> String {
        frequency >= 1_000 ? "\((frequency / 1_000).formatted(.number.precision(.fractionLength(0...1)))) kHz"
            : "\(Int(frequency)) Hz"
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, unit: String = "dB",
                        shows: Bool = true, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set), in: range)
            if shows {
                Text("\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 54, alignment: .trailing)
            }
        }
    }
}
