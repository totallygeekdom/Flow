import FlowCore
import SwiftUI

struct SponsorSegment: Identifiable, Equatable {
    let id: String
    let category: String
    let start: Double
    let end: Double
    /// A highlight: one moment to jump to, not a range.
    let isPoint: Bool
}

/// What one look at the playhead asks the player to do.
struct SponsorTick {
    var seekTo: Double?
    var skipped: String?
    var notice: String?
    var mute: Bool?
}

/// Android's categories, in its settings order, with its names and colors.
struct SponsorCategory: Identifiable {
    let id: String
    let title: String
    let color: Int

    static let all: [SponsorCategory] = [
        .init(id: "sponsor", title: "Sponsor", color: 0x00D100),
        .init(id: "intro", title: "Intro / Intermission", color: 0x00FFFF),
        .init(id: "outro", title: "Outro / Endcard", color: 0x00FFFF),
        .init(id: "selfpromo", title: "Self-promotion", color: 0xFFFF00),
        .init(id: "interaction", title: "Interaction reminder", color: 0xFF00FF),
        .init(id: "poi_highlight", title: "Highlight", color: 0xFF1684),
        .init(id: "music_offtopic", title: "Non-music segment", color: 0xFF8000),
        .init(id: "filler", title: "Filler / Tangent", color: 0x7300FF),
        .init(id: "preview", title: "Preview / Recap", color: 0x008FD6),
        .init(id: "hook", title: "Hook / Greetings", color: 0x395699),
        .init(id: "exclusive_access", title: "Exclusive Access", color: 0x00D100),
    ]

    static func title(_ id: String) -> String { all.first { $0.id == id }?.title ?? id }

    /// Filler, preview, hook and highlight only show on the seek bar until you choose otherwise.
    var defaultAction: String { ["filler", "preview", "hook", "poi_highlight"].contains(id) ? "IGNORE" : "SKIP" }

    var actionKey: String { "sbAction_\(id)" }
    var colorKey: String { "sbColor_\(id)" }

    /// Your color for this category (stored as 0xRRGGBB), or Android's.
    var chosenColor: Color {
        let stored = UserDefaults.profile.object(forKey: colorKey) as? Int
        return Color(argb: 0xFF00_0000 | (stored ?? color))
    }

    static func color(_ id: String) -> Color { (all.first { $0.id == id } ?? all[0]).chosenColor }
}
