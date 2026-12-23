import SwiftUI
import AppKit

/// Android's built-in palettes (ui/theme/FlowPalettes.kt), in its picker's order, as accent colours:
/// each one's primary colour. The Mac keeps its own backgrounds and materials. "SYSTEM" is the Mac's
/// accent colour, standing in for Android's System Default and Material You.
struct ThemePalette: Identifiable {
    let id: String
    let name: String
    let light: UInt32
    let dark: UInt32

    var color: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                           blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        })
    }

    static let all: [ThemePalette] = [
        ThemePalette(id: "DARK", name: "Flow Default", light: 0xFF0000, dark: 0xFF0000),
        ThemePalette(id: "MONOCHROME", name: "Monochrome", light: 0x202020, dark: 0xEEEEEE),
        ThemePalette(id: "CATPPUCCIN", name: "Catppuccin", light: 0x8839EF, dark: 0xCBA6F7),
        ThemePalette(id: "GREEN_APPLE", name: "Green Apple", light: 0x3F7D20, dark: 0xA5D66A),
        ThemePalette(id: "LAVENDER_MIST", name: "Lavender", light: 0x7357A4, dark: 0xD2B8FF),
        ThemePalette(id: "NORDIC_HORIZON", name: "Nord", light: 0x5E81AC, dark: 0x88C0D0),
        ThemePalette(id: "TAKO", name: "Tako", light: 0x6650A4, dark: 0xD0BCFF),
        ThemePalette(id: "YIN_YANG", name: "Yin & Yang", light: 0x343434, dark: 0xFAFAFA),
        ThemePalette(id: "STRAWBERRY_DAIQUIRI", name: "Strawberry Daiquiri", light: 0xB3264F, dark: 0xFFB1C3),
        ThemePalette(id: "KANAGAWA", name: "Kanagawa", light: 0x6F5C2F, dark: 0xE6C384),
        ThemePalette(id: "TOKYO_NIGHT", name: "Tokyo Night", light: 0x34548A, dark: 0x7AA2F7),
        ThemePalette(id: "ROSE_PINE", name: "Rosé Pine", light: 0x907AA9, dark: 0xC4A7E7),
        ThemePalette(id: "EVERFOREST", name: "Everforest", light: 0x8DA101, dark: 0xA7C080),
        ThemePalette(id: "GRUVBOX", name: "Gruvbox", light: 0xB57614, dark: 0xFABD2F),
        ThemePalette(id: "DRACULA", name: "Dracula", light: 0x6D4AA2, dark: 0xBD93F9),
        ThemePalette(id: "SOLARIZED", name: "Solarized", light: 0x268BD2, dark: 0x2AA198),
        ThemePalette(id: "TIDE", name: "Tide", light: 0x247F83, dark: 0x78C6C5),
        ThemePalette(id: "SAGE", name: "Sage", light: 0x5D7456, dark: 0xB4CDA9),
        ThemePalette(id: "CAFFEINE", name: "Caffeine", light: 0x795548, dark: 0xE6C2AA),
        ThemePalette(id: "CLAUDE", name: "Claude", light: 0xC15F3C, dark: 0xE07A58),
        ThemePalette(id: "OCEAN_BLUE", name: "Deep Ocean", light: 0x00629B, dark: 0x4FB3E8),
        ThemePalette(id: "GUNMETAL", name: "Gunmetal", light: 0x455A64, dark: 0x90A4AE),
        ThemePalette(id: "COSMIC_VOID", name: "Cosmic Void", light: 0x5B2DE0, dark: 0xA384FF),
        ThemePalette(id: "CYBERPUNK", name: "Cyberpunk", light: 0xA3008F, dark: 0xFF4DF0),
        ThemePalette(id: "ROYAL_GOLD", name: "Royal Gold", light: 0x7D6300, dark: 0xFFD700),
        ThemePalette(id: "CREAM_LIGHT", name: "Cream Paper", light: 0x7F6157, dark: 0xD7B7A8),
    ]

    static func tint(for id: String) -> Color? { all.first { $0.id == id }?.color }
}

extension View {
    /// Tints this window with the chosen palette's colour.
    func themed() -> some View { modifier(PaletteTint()) }
}

private struct PaletteTint: ViewModifier {
    @AppStorage("appPalette") private var palette = "SYSTEM"

    func body(content: Content) -> some View {
        content.tint(ThemePalette.tint(for: palette))
    }
}
