import SwiftUI
import FlowCore

/// Settings > Subtitles: when captions turn on, and Android's subtitle style options.
struct CaptionSettingsView: View {
    @AppStorage("autoEnableSubtitles") private var autoEnable = false
    @AppStorage("preferredSubtitleLanguage") private var language = "none"
    private let style = CaptionStyle()

    /// The languages Android offers (LanguageCatalog), named by the Mac.
    private static let languages: [(code: String, name: String)] = """
        af sq am ar hy az bn eu be bs bg my ca zh hr cs da nl en et fil fi fr gl ka de el gu ha he hi hu is \
        id it ja kn kk km ko ky lo lv lt mk ms ml mr mn ne
        """
        .split(separator: " ")
        .map { code -> (code: String, name: String) in
            let code = String(code)
            return (code, Locale.current.localizedString(forLanguageCode: code) ?? code)
        }
        .sorted { $0.name < $1.name }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $autoEnable) {
                    Text("Turn Captions On Automatically")
                    Text("Turn on captions in your preferred language")
                }
                Picker(selection: $language) {
                    Text("No preference").tag("none")
                    ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                } label: {
                    Text("Preferred Subtitle Language")
                    Text("Captions open in this language when available. Otherwise Flow translates an existing track.")
                }
            }

            Section("Subtitle Customization") {
                CaptionText(text: "Preview Subtitle Text")
                    .frame(maxWidth: .infinity, minHeight: 70)
                    .background(.gray.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                slider("Font Size: \(Int(style.fontSize))", value: style.$fontSize, range: 12...32, step: 1)
                slider("Position: \(Int(style.bottomPadding))", value: style.$bottomPadding, range: 0...300, step: 10)
                fullscreenPosition

                swatches("Text Color", CaptionStyle.textSwatches, color: style.$textColor, keepsOpacity: true)
                opacitySlider("Text Opacity", color: style.$textColor, from: 0.25)
                swatches("Background Color", CaptionStyle.backgroundSwatches, color: style.$backgroundColor, keepsOpacity: true)
                opacitySlider("Background Opacity", color: style.$backgroundColor)

                Picker("Caption Box", selection: style.$shape) {
                    Text("Lines").tag(CaptionStyle.BoxShape.lines)
                    Text("Box").tag(CaptionStyle.BoxShape.box)
                }
                .pickerStyle(.segmented)
                if style.shape == .box {
                    slider("Corner Radius: \(Int(style.cornerRadius)) dp", value: style.$cornerRadius, range: 0...24, step: 1)
                    slider("Border: \(style.borderWidth.formatted(.number.precision(.fractionLength(1)))) dp",
                           value: style.$borderWidth, range: 0...4, step: 0.5)
                    if style.borderWidth > 0 {
                        swatches("Border Color", CaptionStyle.edgeSwatches, color: style.$borderColor, keepsOpacity: false)
                    }
                } else {
                    // One box replaces the window, so its colour would draw nothing there.
                    swatches("Window Color", CaptionStyle.backgroundSwatches, color: style.$windowColor, keepsOpacity: true)
                    opacitySlider("Window Opacity", color: style.$windowColor)
                }

                Picker("Edge Style", selection: style.$edge) {
                    ForEach(CaptionStyle.Edge.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if style.edge != .noEdge {
                    swatches("Edge Color", CaptionStyle.edgeSwatches, color: style.$edgeColor, keepsOpacity: false)
                }
                Toggle("Bold Text", isOn: style.$isBold)
                Button("Reset to Default") { style.reset() }
            }
        }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        Slider(value: value, in: range, step: step) { Text(label) }
    }

    /// As high as this screen, with one more stop for "Top".
    private var fullscreenPosition: some View {
        let highest = max(300, ((NSScreen.main?.frame.height ?? 900) / 10).rounded(.down) * 10)
        let value = style.fullscreenPadding
        return slider(
            value == CaptionStyle.top ? "Position in fullscreen: Top" : "Position in fullscreen: \(Int(value))",
            value: Binding(
                get: { value == CaptionStyle.top ? highest + 10 : min(value, highest) },
                set: { style.storedFullscreenPadding = $0 > highest ? CaptionStyle.top : $0 }
            ),
            range: 0...(highest + 10),
            step: 10
        )
    }

    private func opacitySlider(_ label: String, color: Binding<Int>, from lowest: Double = 0) -> some View {
        let value = UInt32(truncatingIfNeeded: color.wrappedValue)
        let alpha = Double(value >> 24) / 255
        return Slider(
            value: Binding(
                get: { alpha },
                set: { color.wrappedValue = Int(UInt32(($0 * 255).rounded()) << 24 | value & 0xFF_FFFF) }
            ),
            in: lowest...1
        ) { Text("\(label): \(Int(alpha * 100))%") }
    }

    /// Android's swatches and a custom colour. Picking a colour keeps the layer's opacity, or
    /// gives a see-through layer a readable one.
    private func swatches(_ label: String, _ colors: [Int], color: Binding<Int>, keepsOpacity: Bool) -> some View {
        let current = UInt32(truncatingIfNeeded: color.wrappedValue)
        let pick: (Int) -> Void = { rgb in
            let alpha = keepsOpacity && current >> 24 > 0 ? current >> 24 : keepsOpacity ? 0x99 : 0xFF
            color.wrappedValue = Int(alpha << 24 | UInt32(rgb))
        }
        return LabeledContent(label) {
            HStack(spacing: 8) {
                ForEach(colors, id: \.self) { rgb in
                    let selected = current >> 24 > 0 && current & 0xFF_FFFF == UInt32(rgb)
                    Button { pick(rgb) } label: {
                        Circle()
                            .fill(Color(argb: 0xFF00_0000 | rgb))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(selected ? Color.accentColor : .gray.opacity(0.6),
                                                           lineWidth: selected ? 3 : 1))
                    }
                    .buttonStyle(.plain)
                    .tooltip(String(format: "#%06X", rgb))
                }
                ColorPicker("Custom color", selection: Binding(
                    get: { Color(argb: Int(0xFF00_0000 | current & 0xFF_FFFF)) },
                    set: { new in
                        guard let rgb = NSColor(new).usingColorSpace(.sRGB) else { return }
                        let red = Int((rgb.redComponent * 255).rounded())
                        let green = Int((rgb.greenComponent * 255).rounded())
                        let blue = Int((rgb.blueComponent * 255).rounded())
                        pick(red << 16 | green << 8 | blue)
                    }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
    }
}
