import SwiftUI

/// One option: what its row says, and what search finds it by.
/// Titles must be different within a page, because search scrolls to a row by its title.
struct SettingInfo {
    let title: String
    var summary: String?
    var keywords: [String] = []

    init(_ title: String, _ summary: String? = nil, keywords: [String] = []) {
        self.title = title
        self.summary = summary
        self.keywords = keywords
    }
}

@MainActor
struct SettingsPage: Identifiable {
    nonisolated let id: String
    let title: String
    let symbol: String
    /// The sidebar page a sub-page is opened from.
    var parent: String?
    let settings: [SettingInfo]
    let content: () -> AnyView

    init(id: String, title: String, symbol: String, parent: String? = nil, settings: [SettingInfo],
         @ViewBuilder content: @escaping () -> some View) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.parent = parent
        self.settings = settings
        self.content = { AnyView(content()) }
    }
}

extension EnvironmentValues {
    /// The title of the setting that was just picked from search.
    var highlightedSetting: String? {
        get { self[HighlightedSettingKey.self] }
        set { self[HighlightedSettingKey.self] = newValue }
    }
}

private struct HighlightedSettingKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

/// A row's title, with its description underneath.
struct SettingLabel: View {
    let info: SettingInfo
    @Environment(\.highlightedSetting) private var highlighted

    init(_ info: SettingInfo) { self.info = info }

    var body: some View {
        Text(info.title)
            .foregroundStyle(highlighted == info.title ? Color.accentColor : Color.primary)
        if let summary = info.summary { Text(summary) }
    }
}

struct SettingToggle: View {
    let info: SettingInfo
    @Binding var isOn: Bool

    init(_ info: SettingInfo, isOn: Binding<Bool>) {
        self.info = info
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { SettingLabel(info) }
            .id(info.title)
    }
}

struct SettingPicker<Value: Hashable, Options: View>: View {
    let info: SettingInfo
    @Binding var selection: Value
    let options: Options

    init(_ info: SettingInfo, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.info = info
        _selection = selection
        self.options = options()
    }

    var body: some View {
        Picker(selection: $selection) { options } label: { SettingLabel(info) }
            .id(info.title)
    }
}

/// A row that opens another Settings page.
struct SettingLink: View {
    let info: SettingInfo
    let page: String

    init(_ info: SettingInfo, page: String) {
        self.info = info
        self.page = page
    }

    var body: some View {
        PageLink(page) {
            HStack {
                SettingLabel(info)
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
        .id(info.title)
    }
}
