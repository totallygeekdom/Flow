import SwiftUI
import UniformTypeIdentifiers

/// The full equalizer in a sheet: two columns from the player, as Android lays it out on a tablet,
/// and one from Settings.
struct EqualizerSheet: View {
    let twoPane: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            EqualizerView(twoPane: twoPane)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: twoPane ? 880 : 500, height: 640)
    }
}

/// Android's equalizer page: the curve, presets, parametric or graphic bands, preamp, bass boost
/// and spatial sound.
struct EqualizerView: View {
    var twoPane = false

    private var effects: AudioEffects { .shared }
    private var equalizer: EqualizerSnapshot { effects.equalizer }

    private enum NameRequest: Identifiable {
        case saveAs, rename(EqualizerSnapshot.Preset), duplicate(EqualizerSnapshot.Preset)

        var id: String {
            switch self {
            case .saveAs: "save"
            case .rename(let preset): "rename \(preset.id)"
            case .duplicate(let preset): "duplicate \(preset.id)"
            }
        }
    }

    private struct Message {
        let id = UUID()
        let text: String
        var undo: (() -> Void)?
    }

    @State private var showsPresets = false
    @State private var selected: Int?
    @State private var undo: [String] = []
    @State private var message: Message?
    @State private var naming: NameRequest?
    @State private var choosingFile = false
    @State private var pasting = false
    @State private var found: EqualizerImport?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if showsPresets {
                presetsPage
            } else if twoPane {
                HStack(spacing: 0) {
                    column {
                        presetCard
                        graph(height: 280)
                        modePicker
                        soundCard
                    }
                    .frame(width: 440)
                    Divider()
                    column {
                        if equalizer.graphic {
                            graphicBands
                        } else {
                            if let index = selectedBand { editor(index) }
                            bandList(inlineEditor: false)
                        }
                    }
                }
            } else {
                column {
                    presetCard
                    graph(height: 200)
                    modePicker
                    if equalizer.graphic { graphicBands } else { bandList(inlineEditor: true) }
                    soundCard
                }
            }
        }
        .overlay(alignment: .bottom) { toast }
        .onAppear { effects.reload() }
        .onDisappear { effects.preview(nil) }
        .sheet(item: $naming) { request in nameSheet(request) }
        .sheet(isPresented: $pasting) { EqualizerPasteSheet { read($0, fileName: nil) } }
        .sheet(item: $found) { found in
            EqualizerImportSheet(found: found, json: equalizer.json) { name in
                edit { CoreEqualizer.confirmImport($0, found, name: name) }
                show("Preset imported")
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.plainText, .text, .data]) { result in
            if case .success(let url) = result { importFile(url) }
        }
    }

    private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content() }
                .padding(14)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Changes

    /// Makes a change and remembers what was there, for Undo.
    private func edit(_ change: (String) -> EqualizerSnapshot) {
        let before = equalizer.json
        effects.change(change)
        guard equalizer.json != before else { return }
        undo.append(before)
        if undo.count > 50 { undo.removeFirst() }
    }

    private func show(_ text: String, undo: (() -> Void)? = nil) {
        message = Message(text: text, undo: undo)
    }

    private var selectedBand: Int? {
        guard !equalizer.graphic, let selected, equalizer.bands.indices.contains(selected) else { return nil }
        return selected
    }

    private func add(frequency: Double = 1_000, gain: Double = 0) {
        let count = equalizer.bands.count
        edit { CoreEqualizer.addBand($0, frequency: frequency, gain: gain) }
        if equalizer.bands.count > count { selected = count }
    }

    private func remove(_ index: Int) {
        let before = equalizer.json
        selected = nil
        edit { CoreEqualizer.removeBand($0, index) }
        show("Band removed") { edit { _ in CoreEqualizer.state(before) } }
    }

    private func read(_ text: String, fileName: String?) {
        if let read = CoreEqualizer.readImport(equalizer.json, text: text, fileName: fileName) {
            found = read
        } else {
            show("No filters found in that text")
        }
    }

    private func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let file = try? FileHandle(forReadingFrom: url),
              let data = try? file.read(upToCount: 64 * 1024) else {
            show("Could not read that file")
            return
        }
        try? file.close()
        read(String(decoding: data, as: UTF8.self), fileName: url.deletingPathExtension().lastPathComponent)
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 12) {
            if showsPresets {
                IconButton("Back", systemImage: "chevron.left") { showsPresets = false }
                Text("Presets").font(.headline)
                Spacer()
            } else {
                Text("Equalizer").font(.headline)
                Spacer()
                IconButton("Undo", systemImage: "arrow.uturn.backward") {
                    guard let previous = undo.popLast() else { return }
                    effects.change { _ in CoreEqualizer.state(previous) }
                }
                .disabled(undo.isEmpty)
                Button {} label: { Image(systemName: "square.split.2x1") }
                    .buttonStyle(HoldButtonStyle { held in
                        effects.preview(held ? CoreEqualizer.setEnabled(equalizer.json, false).json : nil)
                    })
                    .tooltip("Hold to hear it without the equalizer")
                Menu {
                    Button("Presets") { showsPresets = true }
                    Button("Import a File…") { choosingFile = true }
                    Button("Paste Text…") { pasting = true }
                    ShareLink("Export", item: CoreEqualizer.exportText(equalizer.json))
                    Button("Reset") {
                        let before = equalizer.json
                        edit { CoreEqualizer.reset($0) }
                        if equalizer.json != before {
                            show("Curve reset") { edit { _ in CoreEqualizer.state(before) } }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .tooltip("More options")
            }
        }
        .buttonStyle(.borderless)
        .padding(12)
    }

    private var presetCard: some View {
        GroupBox {
            VStack(spacing: 8) {
                Toggle(isOn: Binding(
                    get: { equalizer.enabled },
                    set: { on in edit { CoreEqualizer.setEnabled($0, on) } }
                )) {
                    Text("Equalizer").frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                Divider()
                HStack {
                    Button {
                        showsPresets = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(equalizer.presetName)
                                Text(equalizer.edited ? "Edited" : "Presets").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    if equalizer.edited {
                        if equalizer.presetID != nil {
                            Button("Revert") { edit { CoreEqualizer.revert($0) } }
                        }
                        if equalizer.canSave {
                            Button("Save") {
                                edit { CoreEqualizer.save($0) }
                                show("Preset saved")
                            }
                        } else {
                            Button("Save As…") { naming = .saveAs }
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private func graph(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            EqualizerGraph(
                bands: equalizer.bands,
                bassBoost: equalizer.bassBoost,
                selected: selectedBand,
                showsPoints: !equalizer.graphic,
                editable: !equalizer.graphic,
                onSelect: { selected = $0 },
                onAdd: { add(frequency: $0, gain: $1) },
                onPreview: { dragged in
                    effects.preview(dragged.map { CoreEqualizer.setBand(equalizer.json, $0.0, $0.1).json })
                },
                onCommit: { index, band in
                    selected = index
                    edit { CoreEqualizer.setBand($0, index, band) }
                }
            )
            .frame(height: height)
            if !equalizer.graphic && equalizer.bands.isEmpty {
                Text("Click the curve to add a band").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var modePicker: some View {
        Picker("Mode", selection: Binding(
            get: { equalizer.graphic },
            set: { on in selected = nil; edit { CoreEqualizer.setGraphic($0, on) } }
        )) {
            Text("Parametric").tag(false)
            Text("Graphic").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var graphicBands: some View {
        GroupBox {
            HStack(spacing: 0) {
                ForEach(Array(equalizer.bands.enumerated()), id: \.offset) { index, band in
                    VStack(spacing: 6) {
                        Text(EqualizerText.signed(band.gain)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        EqualizerBandSlider(value: band.gain, label: EqualizerText.frequency(band.frequency)) { gain in
                            edit { CoreEqualizer.setGraphicGain($0, index, gain) }
                        }
                        .frame(width: 24, height: 200)
                        Text(band.frequency >= 1_000 ? "\(Int((band.frequency / 1_000).rounded()))k"
                            : "\(Int(band.frequency))")
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func bandList(inlineEditor: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bands").font(.headline)
                Spacer()
                Text("\(equalizer.bands.count) of 20").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(equalizer.bands.enumerated()), id: \.offset) { index, band in
                bandRow(index, band)
                // With one column the chosen band opens under its row.
                if inlineEditor && selectedBand == index { editor(index) }
            }
            Button("Add Band", systemImage: "plus") { add() }
                .disabled(equalizer.bands.count >= 20)
        }
    }

    private func bandRow(_ index: Int, _ band: EqualizerSnapshot.Band) -> some View {
        let q = "Q \(band.q.formatted(.number.precision(.fractionLength(2))))"
        let picked = selectedBand == index
        return HStack(spacing: 10) {
            Button {
                selected = picked ? nil : index
            } label: {
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(picked ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(width: 24, height: 24)
                        .background(picked ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Circle())
                    VStack(alignment: .leading) {
                        Text("\(EqualizerText.type(band.type)) · \(EqualizerText.frequency(band.frequency))")
                        Text(band.hasGain ? "\(EqualizerText.gain(band.gain)) · \(q)" : q)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()
            Toggle("Band \(index + 1)", isOn: Binding(
                get: { band.isOn },
                set: { on in
                    var changed = band
                    changed.isOn = on
                    edit { CoreEqualizer.setBand($0, index, changed) }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
        }
        .padding(8)
        .background(picked ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.4)),
                    in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func editor(_ index: Int) -> some View {
        if equalizer.bands.indices.contains(index) {
            let band = equalizer.bands[index]
            let set = { (change: (inout EqualizerSnapshot.Band) -> Void) in
                var changed = band
                change(&changed)
                edit { CoreEqualizer.setBand($0, index, changed) }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Band \(index + 1)").font(.title3.weight(.semibold))
                        Spacer()
                        IconButton("Remove band", systemImage: "trash") { remove(index) }
                            .buttonStyle(.borderless)
                    }
                    Picker("Type", selection: Binding(
                        get: { band.type },
                        set: { type in
                            if type != band.type { set { $0.type = type; $0.q = CoreEqualizer.defaultQ(type) } }
                        }
                    )) {
                        ForEach(EqualizerText.filterTypes, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    EqualizerValueField(label: "Frequency", value: band.frequency, range: 20...20_000, step: 1,
                                        rangeText: "20 to 20,000 Hz", decimals: 0, suffix: "Hz",
                                        set: { value in set { $0.frequency = value.rounded() } }) {
                        // Frequency and Q slide on log scales, as they are heard.
                        Slider(value: Binding(
                            get: { CoreEqualizer.fraction(of: band.frequency) },
                            set: { at in set { $0.frequency = CoreEqualizer.frequency(at: at).rounded() } }
                        ), in: 0...1)
                    }
                    if band.hasGain {
                        EqualizerValueField(label: "Gain", value: band.gain, range: -24...24, step: 0.1,
                                            rangeText: "−24 to +24 dB", decimals: 1, suffix: "dB",
                                            set: { value in set { $0.gain = (value * 10).rounded() / 10 } }) {
                            Slider(value: Binding(
                                get: { band.gain },
                                set: { value in set { $0.gain = (value * 10).rounded() / 10 } }
                            ), in: -24...24)
                        }
                    }
                    EqualizerValueField(label: "Q", value: band.q, range: 0.1...20, step: 0.01,
                                        rangeText: "0.1 to 20", decimals: 2,
                                        set: { value in set { $0.q = (value * 100).rounded() / 100 } }) {
                        Slider(value: Binding(
                            get: { log(band.q / 0.1) / log(200) },
                            set: { at in set { $0.q = (0.1 * pow(200, at) * 100).rounded() / 100 } }
                        ), in: 0...1)
                    }
                }
                .padding(8)
            }
            // A different band starts its fields afresh.
            .id(index)
        }
    }

    private var soundCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sound").font(.headline)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { equalizer.autoPreamp },
                        set: { on in edit { CoreEqualizer.setAutoPreamp($0, on) } }
                    )) {
                        row("Auto preamp", equalizer.autoPreampDb < -0.05
                            ? "\(EqualizerText.gain(equalizer.autoPreampDb)), protects a \(EqualizerText.gain(-equalizer.autoPreampDb)) peak"
                            : "No boost to protect against")
                    }
                    .toggleStyle(.switch)
                    if !equalizer.autoPreamp {
                        HStack {
                            Text("Preamp")
                            Spacer()
                            Text(EqualizerText.gain(equalizer.preamp)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Slider(value: Binding(
                            get: { equalizer.preamp },
                            set: { db in edit { CoreEqualizer.setPreamp($0, db) } }
                        ), in: -24...24)
                        .accessibilityLabel("Preamp")
                    }
                    Divider()
                    EqualizerBassSlider(value: equalizer.bassBoost) { db in edit { CoreEqualizer.setBassBoost($0, db) } }
                        .disabled(!equalizer.enabled)
                    Divider()
                    let isWide = equalizer.spatialSound != "OFF"
                    Toggle(isOn: Binding(
                        get: { isWide },
                        set: { on in edit { CoreEqualizer.setSpatialSound($0, on ? "MEDIUM" : "OFF") } }
                    )) {
                        row("Spatial sound", "Widens stereo on any headphones")
                    }
                    .toggleStyle(.switch)
                    .disabled(!equalizer.enabled)
                    if isWide {
                        Picker("Strength", selection: Binding(
                            get: { equalizer.spatialSound },
                            set: { level in edit { CoreEqualizer.setSpatialSound($0, level) } }
                        )) {
                            Text("Low").tag("LOW")
                            Text("Medium").tag("MEDIUM")
                            Text("High").tag("HIGH")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .disabled(!equalizer.enabled)
                    }
                }
                .padding(6)
            }
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Presets

    private var presetsPage: some View {
        let yours = equalizer.presets.filter(\.isYours)
        return List {
            Section {
                Button("Import a File…", systemImage: "doc.badge.arrow.up") { choosingFile = true }
                    .help("AutoEQ or EqualizerAPO text")
                Button("Paste Text…", systemImage: "doc.on.clipboard") { pasting = true }
            }
            .buttonStyle(.plain)
            if !yours.isEmpty {
                Section("Your presets") {
                    ForEach(yours) { preset in
                        HStack {
                            presetButton(preset)
                            Menu {
                                presetActions(preset)
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .tooltip("More options")
                        }
                        .contextMenu { presetActions(preset) }
                    }
                }
            }
            Section("Built-in") {
                ForEach(equalizer.presets.filter { !$0.isYours }) { presetButton($0) }
            }
        }
    }

    private func presetButton(_ preset: EqualizerSnapshot.Preset) -> some View {
        Button {
            selected = nil
            edit { CoreEqualizer.selectPreset($0, preset.id) }
            showsPresets = false
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(preset.name)
                    if !preset.summary.isEmpty { Text(preset.summary).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if preset.id == equalizer.presetID { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }

    @ViewBuilder
    private func presetActions(_ preset: EqualizerSnapshot.Preset) -> some View {
        Button("Rename…", systemImage: "pencil") { naming = .rename(preset) }
        Button("Duplicate…", systemImage: "plus.square.on.square") { naming = .duplicate(preset) }
        ShareLink("Export", item: CoreEqualizer.exportText(equalizer.json, preset: preset.id))
        Button("Delete", systemImage: "trash", role: .destructive) {
            let before = equalizer.json
            edit { CoreEqualizer.deletePreset($0, preset.id) }
            show("Preset deleted") { edit { _ in CoreEqualizer.state(before) } }
        }
    }

    @ViewBuilder
    private func nameSheet(_ request: NameRequest) -> some View {
        let json = equalizer.json
        switch request {
        case .saveAs:
            EqualizerNameSheet(title: "Save As", initial: "", json: json) { name in
                edit { CoreEqualizer.saveAs($0, name: name) }
                show("Preset saved")
            }
        case .rename(let preset):
            EqualizerNameSheet(title: "Rename", initial: preset.name, json: json, except: preset.id) { name in
                edit { CoreEqualizer.rename($0, preset.id, name: name) }
            }
        case .duplicate(let preset):
            EqualizerNameSheet(title: "Duplicate", initial: "\(preset.name) copy", json: json) { name in
                edit { CoreEqualizer.duplicate($0, preset.id, name: name) }
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let message {
            HStack(spacing: 12) {
                Text(message.text)
                if let undo = message.undo {
                    Button("Undo") {
                        undo()
                        self.message = nil
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(in: Capsule())
            .padding(12)
            .task(id: message.id) {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { self.message = nil }
            }
        }
    }
}

/// Down while held: how "compare" hears the sound without the equalizer.
private struct HoldButtonStyle: ButtonStyle {
    let held: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
            .onChange(of: configuration.isPressed) { held(configuration.isPressed) }
    }
}
