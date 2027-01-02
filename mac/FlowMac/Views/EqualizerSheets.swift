import SwiftUI

/// Names a preset, refusing one that's already used.
struct EqualizerNameSheet: View {
    let title: String
    let json: String
    var except: String?
    let save: (String) -> Void
    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(title: String, initial: String, json: String, except: String? = nil, save: @escaping (String) -> Void) {
        self.title = title
        self.json = json
        self.except = except
        self.save = save
        _name = State(initialValue: initial)
    }

    private var isBlank: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var isTaken: Bool { !isBlank && !CoreEqualizer.isNameAvailable(json, name, except: except) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            EqualizerNameField(name: $name, isTaken: isTaken)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save") {
                    save(name)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isBlank || isTaken)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

private struct EqualizerNameField: View {
    @Binding var name: String
    let isTaken: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                // Android's longest preset name.
                .onChange(of: name) { if name.count > 40 { name = String(name.prefix(40)) } }
            if isTaken { Text("A preset with this name exists").font(.caption).foregroundStyle(.red) }
        }
    }
}

struct EqualizerPasteSheet: View {
    let read: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste Text").font(.headline)
            Text("Paste an AutoEQ or EqualizerAPO preset").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.caption.monospaced())
                .frame(height: 180)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Import") {
                    let pasted = text
                    dismiss()
                    // Two sheets can't swap in one turn.
                    Task { read(pasted) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

/// What a file or paste holds, and what auto preamp will do with it, before anything is saved.
struct EqualizerImportSheet: View {
    let found: EqualizerImport
    let json: String
    let confirm: (String) -> Void
    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(found: EqualizerImport, json: String, confirm: @escaping (String) -> Void) {
        self.found = found
        self.json = json
        self.confirm = confirm
        _name = State(initialValue: found.suggestedName)
    }

    private var isBlank: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var isTaken: Bool { !isBlank && !CoreEqualizer.isNameAvailable(json, name) }

    private var notes: String {
        var notes: [String] = []
        if found.skipped > 0 { notes.append("\(found.skipped) empty or unsupported filters skipped.") }
        if found.truncated { notes.append("Only the first 20 filters are kept.") }
        if found.peak > 0 { notes.append("Peaks at \(EqualizerText.gain(found.peak)). Auto preamp brings it to 0 dB.") }
        return notes.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Preset").font(.headline)
            EqualizerGraph(bands: found.bands, showsPoints: false, showsLabels: false)
                .frame(height: 96)
            Text("\(found.bands.count) filters, preamp \(EqualizerText.gain(found.preamp))")
            if !notes.isEmpty { Text(notes).font(.callout).foregroundStyle(.secondary) }
            EqualizerNameField(name: $name, isTaken: isTaken)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Import") {
                    confirm(name)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isBlank || isTaken)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

/// The equalizer as the player shows it: on or off, a picture of the curve, presets one click
/// away, bass boost and the way into the full editor.
struct EqualizerQuickPanel: View {
    @Environment(AppState.self) private var appState
    private var effects: AudioEffects { .shared }
    private var equalizer: EqualizerSnapshot { effects.equalizer }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { equalizer.enabled },
                set: { on in effects.change { CoreEqualizer.setEnabled($0, on) } }
            )) {
                VStack(alignment: .leading) {
                    Text("Equalizer")
                    Text(equalizer.edited && equalizer.presetID != nil ? "\(equalizer.presetName) · Edited" : equalizer.presetName)
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            Button { appState.showsEqualizer = true } label: {
                EqualizerGraph(bands: equalizer.bands, bassBoost: equalizer.bassBoost,
                               showsPoints: false, showsLabels: false)
                    .frame(height: 100)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tooltip("Edit equalizer")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    // Yours first, as on Android.
                    ForEach(equalizer.presets.filter(\.isYours) + equalizer.presets.filter { !$0.isYours }) { preset in
                        FlowChip(preset.name, isSelected: preset.id == equalizer.presetID) {
                            effects.change { CoreEqualizer.selectPreset($0, preset.id) }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            EqualizerBassSlider(value: equalizer.bassBoost) { db in effects.change { CoreEqualizer.setBassBoost($0, db) } }
                .disabled(!equalizer.enabled)
            Button("Edit Equalizer…", systemImage: "slider.horizontal.3") { appState.showsEqualizer = true }
                .frame(maxWidth: .infinity)
        }
        .controlSize(.small)
        .onAppear { effects.reload() }
    }
}
