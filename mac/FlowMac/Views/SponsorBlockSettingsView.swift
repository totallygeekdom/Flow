import SwiftUI

/// Settings > SponsorBlock, with Android's options and defaults.
struct SponsorBlockSettingsView: View {
    @Environment(PlayerController.self) private var controller
    @AppStorage("sponsorBlockEnabled") private var enabled = false
    @AppStorage("sbStartOff") private var startOff = false
    @AppStorage("sbSkipNotice") private var skipNotice = true
    @AppStorage("sbSkipButtonStyle") private var buttonStyle = "FULL"
    @AppStorage("overlaySponsorBlockEnabled") private var playerButton = true

    var body: some View {
        Form {
            Toggle(isOn: $enabled) {
                Text("SponsorBlock")
                Text("Skip sponsored and other marked parts of videos (sponsor.ajay.app)")
            }
            Group {
                Toggle(isOn: $startOff) {
                    Text("Start videos with it off")
                    Text("Turn it on for a video from the player")
                }
                Toggle(isOn: $skipNotice) {
                    Text("Show skip message")
                    Text("Shows a message when a segment is skipped")
                }
                Picker("Skip button style", selection: $buttonStyle) {
                    Text("Full (names the segment)").tag("FULL")
                    Text("Compact (just Skip)").tag("COMPACT")
                    Text("Icon only").tag("ICON_ONLY")
                }
                Toggle(isOn: $playerButton) {
                    Text("SponsorBlock Button")
                    Text("Shown when SponsorBlock is on and the video has segments")
                }
                Section("Segment actions") {
                    ForEach(SponsorCategory.all) { category in
                        SponsorCategoryRow(category: category, onChange: controller.applySponsorBlockSettings)
                    }
                }
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { controller.applySponsorBlockSettings() }
        .onChange(of: startOff) { controller.applySponsorBlockSettings() }
    }
}

private struct SponsorCategoryRow: View {
    let category: SponsorCategory
    let onChange: () -> Void
    @State private var action = ""
    @State private var color = Color.clear

    var body: some View {
        HStack {
            ColorPicker("Color for \(category.title)", selection: $color, supportsOpacity: false)
                .labelsHidden()
                .help("Segment highlight color")
            Picker(category.title, selection: $action) {
                if category.id == "poi_highlight" {
                    Text("Show a jump button").tag("SKIP_BUTTON")
                } else {
                    Text("Skip automatically").tag("SKIP")
                    Text("Skip automatically once").tag("SKIP_ONCE")
                    Text("Show a skip button").tag("SKIP_BUTTON")
                    Text("Notify").tag("SHOW_TOAST")
                    Text("Mute").tag("MUTE")
                }
                Text("Show in seek bar").tag("IGNORE")
                Text("Disable").tag("DISABLED")
            }
            if UserDefaults.standard.object(forKey: category.colorKey) != nil {
                IconButton("Reset to default color", systemImage: "arrow.uturn.backward") {
                    UserDefaults.standard.removeObject(forKey: category.colorKey)
                    color = category.chosenColor
                }
                .buttonStyle(.borderless)
            }
        }
        .onAppear {
            action = UserDefaults.standard.string(forKey: category.actionKey) ?? category.defaultAction
            color = category.chosenColor
        }
        .onChange(of: action) { old, new in
            guard !old.isEmpty else { return }
            UserDefaults.standard.set(new, forKey: category.actionKey)
            onChange()
        }
        .onChange(of: color) { _, new in
            guard let rgb = NSColor(new).usingColorSpace(.sRGB),
                  let current = NSColor(category.chosenColor).usingColorSpace(.sRGB) else { return }
            let pack = { (c: NSColor) in
                Int((c.redComponent * 255).rounded()) << 16 | Int((c.greenComponent * 255).rounded()) << 8
                    | Int((c.blueComponent * 255).rounded())
            }
            if pack(rgb) != pack(current) { UserDefaults.standard.set(pack(rgb), forKey: category.colorKey) }
        }
    }
}
