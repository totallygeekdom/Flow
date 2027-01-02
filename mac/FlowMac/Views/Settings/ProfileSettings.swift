import SwiftUI

extension SettingsPage {
    static let profiles = SettingsPage(
        id: "profiles", title: "Profiles", symbol: "person.2",
        settings: [ProfileSettings.add]
    ) { ProfileSettings() }
}

/// Android's Profiles page. "Ask who's watching" isn't here: Android shows it on TVs only.
struct ProfileSettings: View {
    static let add = SettingInfo("Add profile", "Each profile keeps its own feed, history and settings",
                                 keywords: ["profile", "user", "person", "family", "account", "switch user"])

    private let model = ProfilesModel.shared
    @State private var editing: ProfileItem?
    @State private var adds = false

    var body: some View {
        Form {
            Section {
                ForEach(model.profiles) { profile in
                    HStack(spacing: 10) {
                        ProfileAvatar(profile: profile, size: 32)
                        VStack(alignment: .leading) {
                            Text(profile.displayName)
                            let status = status(of: profile)
                            if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if profile.id != model.runningId {
                            Button("Switch") { Task { await model.switchTo(profile.id) } }
                        }
                        IconButton("Profile settings, \(profile.displayName)", systemImage: "gearshape") {
                            editing = profile
                        }
                        .buttonStyle(.borderless)
                    }
                    .disabled(model.isWorking)
                }
            }
            Section {
                Button { adds = true } label: { SettingLabel(Self.add) }
                    .buttonStyle(.plain)
                    .disabled(model.isAtLimit || model.isWorking)
                    .id(Self.add.title)
            } footer: {
                Text("""
                \(model.profiles.count) of \(model.maxProfiles) profiles

                Profiles keep feeds, history and settings apart. They are not locked, so anyone using this Mac can switch. Downloads, language, region and player controls are shared by all profiles.
                """)
            }
        }
        .task { await model.load() }
        .sheet(item: $editing) { ProfileEditor(existing: $0) }
        .sheet(isPresented: $adds) { ProfileEditor(existing: nil) }
    }

    private func status(of profile: ProfileItem) -> String {
        var parts: [String] = []
        if profile.id == model.runningId { parts.append("In use") }
        // Only the main profile syncs for now.
        if profile.id == model.defaultId { parts.append("Main profile") }
        return parts.joined(separator: " · ")
    }
}
