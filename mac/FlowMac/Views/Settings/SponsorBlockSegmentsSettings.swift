import FlowCore
import SwiftUI

extension SettingsPage {
    static let sponsorBlockSegments = SettingsPage(
        id: "sponsorblock_segments", title: "SponsorBlock Segment Actions", symbol: "shield",
        parent: "integrations", settings: []
    ) { SponsorBlockSegmentsSettings() }
}

/// What SponsorBlock does with each kind of segment, and the color it marks it with.
struct SponsorBlockSegmentsSettings: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        Form {
            ForEach(SponsorCategory.all) { category in
                SponsorCategoryRow(category: category, onChange: player.applySponsorBlockSettings)
            }
        }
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
                .hoverHelp("Segment highlight color")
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
            if UserDefaults.profile.object(forKey: category.colorKey) != nil {
                IconButton("Reset to default color", systemImage: "arrow.uturn.backward") {
                    UserDefaults.profile.removeObject(forKey: category.colorKey)
                    color = category.chosenColor
                }
                .buttonStyle(.borderless)
            }
        }
        .onAppear {
            action = UserDefaults.profile.string(forKey: category.actionKey) ?? category.defaultAction
            color = category.chosenColor
        }
        .onChange(of: action) { old, new in
            guard !old.isEmpty else { return }
            UserDefaults.profile.set(new, forKey: category.actionKey)
            onChange()
        }
        .onChange(of: color) { _, new in
            guard let rgb = NSColor(new).usingColorSpace(.sRGB),
                  let current = NSColor(category.chosenColor).usingColorSpace(.sRGB) else { return }
            let pack = { (c: NSColor) in
                Int((c.redComponent * 255).rounded()) << 16 | Int((c.greenComponent * 255).rounded()) << 8
                    | Int((c.blueComponent * 255).rounded())
            }
            if pack(rgb) != pack(current) { UserDefaults.profile.set(pack(rgb), forKey: category.colorKey) }
        }
    }
}
