import SwiftUI
import FlowCore

/// Every Settings page, grouped and named as Flow on Android groups and names them.
///
/// **Adding a setting** takes two steps, both in that page's own file:
/// 1. describe it with a `static let` `SettingInfo`, and list it in the page's `settings`
///    (that list is what search reads);
/// 2. show it with `SettingToggle`, `SettingPicker` or `SettingLabel` using that `SettingInfo`.
///
/// **Adding a page**: write its file, then add it to `groups` (or `subpages`) below.
extension SettingsPage {
    /// The sidebar, top to bottom.
    static let groups: [(title: String?, pages: [SettingsPage])] = [
        (nil, [.profiles, .yourTaste, .topics]),
        ("Look & feel", [.appearance]),
        ("Watching", [.playback, .quality, .language, .feeds, .subscriptions, .integrations]),
        ("Your data", [.history, .downloads, .linkedDevices, .backup]),
        ("System", [.network, .notifications, .wellbeing, .security, .diagnostics, .about]),
    ]

    /// Pages opened from a row on another page, as on Android, rather than from the sidebar.
    static let subpages: [SettingsPage] = [.hiddenContent, .discoverChannels, .dateTime, .playerAppearance, .sponsorBlockSegments]

    static let all = groups.flatMap(\.pages) + subpages

    static func named(_ id: String) -> SettingsPage {
        all.first { $0.id == id } ?? .appearance
    }

    static let searchEntries: [SettingsSearch.Entry] = all.flatMap { page in
        page.settings.map {
            SettingsSearch.Entry(page: page.id, pageTitle: page.title, title: $0.title,
                                 summary: $0.summary, keywords: $0.keywords)
        }
    }
}
