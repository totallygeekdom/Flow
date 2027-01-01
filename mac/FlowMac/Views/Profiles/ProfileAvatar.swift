import SwiftUI
import FlowCore

/// Android's eight profile colours. A profile with none, or one this build doesn't know, wears the
/// app's accent colour.
enum ProfileColors {
    static let all: [(key: String, name: String, rgb: UInt32)] = [
        ("blue", "Blue", 0x3B6FD8), ("teal", "Teal", 0x00897B), ("green", "Green", 0x43A047),
        ("amber", "Amber", 0xF2A900), ("orange", "Orange", 0xEF6C00), ("red", "Red", 0xD93F3F),
        ("pink", "Pink", 0xD6457F), ("purple", "Purple", 0x7E57C2),
    ]

    static func color(_ key: String) -> Color {
        guard let rgb = all.first(where: { $0.key == key })?.rgb else { return .accentColor }
        return Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255,
                     blue: Double(rgb & 0xFF) / 255)
    }

    /// Android's emoji choices.
    static let emoji = ["🎧", "📚", "🎮", "🍳", "⚽", "🌙", "🎬", "🎨", "🐶", "🌱"]
}

/// A profile as a circle in its colour, showing its photo, its emoji or its name's first character.
struct ProfileAvatar: View {
    let profile: ProfileItem
    var size: CGFloat = 40
    /// A picture picked in the editor and not stored yet.
    var pendingPhoto: URL?

    var body: some View {
        ZStack {
            Circle().fill(ProfileColors.color(profile.colorKey).opacity(0.25))
            if let image = photo {
                Image(nsImage: image).resizable().scaledToFill()
            } else if profile.avatarKind == "emoji", !profile.emoji.isEmpty {
                Text(profile.emoji).font(.system(size: size * 0.5))
            } else {
                Text(profile.displayName.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(ProfileColors.color(profile.colorKey))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // The name beside it is what VoiceOver reads.
        .accessibilityHidden(true)
    }

    private var photo: NSImage? {
        if let pendingPhoto { return NSImage(contentsOf: pendingPhoto) }
        guard profile.avatarKind == "photo" else { return nil }
        return NSImage(contentsOf: ProfileStorage.photo(of: profile.id))
    }
}
