import SwiftUI
import AppKit

/// Settings > Appearance > App Icon: Android's launcher icons, drawn in the Mac's shape
/// (`scripts/app-icons.mjs`).
struct AppIconChoice: Identifiable {
    /// Android's launcher alias, so a backup carries the choice both ways.
    let id: String
    let name: String

    var image: NSImage? { NSImage(named: String(id.dropFirst())) }

    static let key = "appIcon"
    static let standard = AppIconChoice(id: ".IconFlowRed", name: "Flow Red")

    /// Android's order (util/AppIcons.kt) and names.
    static let all = [
        standard,
        AppIconChoice(id: ".IconFlowLight", name: "Flow Light"),
        AppIconChoice(id: ".IconFlowPlay", name: "Flow Play"),
        AppIconChoice(id: ".IconAmoled", name: "AMOLED Dark"),
        AppIconChoice(id: ".IconMonochrome", name: "Monochrome"),
        AppIconChoice(id: ".IconGhost", name: "Ghost"),
        AppIconChoice(id: ".IconDynamic", name: "Material You"),
        AppIconChoice(id: ".IconMaterialSky", name: "Material Sky"),
        AppIconChoice(id: ".IconMaterialMint", name: "Material Mint"),
        AppIconChoice(id: ".IconExpressiveScallop", name: "Scallop"),
        AppIconChoice(id: ".IconExpressiveSegmented", name: "Segmented F"),
        AppIconChoice(id: ".IconExpressivePlay", name: "Sunny Play"),
        AppIconChoice(id: ".IconExpressiveSky", name: "Sky Clover"),
        AppIconChoice(id: ".IconExpressiveMint", name: "Mint Flower"),
        AppIconChoice(id: ".IconExpressiveCookie", name: "Night Cookie"),
        AppIconChoice(id: ".IconExpressiveOval", name: "Oval"),
        AppIconChoice(id: ".IconExpressivePill", name: "Pill"),
    ]

    static func named(_ id: String) -> AppIconChoice {
        all.first { $0.id == id } ?? standard
    }

    /// Changes the Dock icon of the running app. It never touches the app on disk, which would
    /// break its signature. nil hands the Dock back the icon the app was built with.
    @MainActor
    static func apply(_ id: String) {
        let choice = named(id)
        NSApp.applicationIconImage = choice.id == standard.id ? nil : choice.image
    }
}

/// Keeps the Dock icon on the saved choice, from launch and after a backup import.
struct FollowsAppIcon: ViewModifier {
    @AppStorage(AppIconChoice.key, store: .standard) private var icon = AppIconChoice.standard.id

    func body(content: Content) -> some View {
        content.onChange(of: icon, initial: true) { AppIconChoice.apply(icon) }
    }
}
