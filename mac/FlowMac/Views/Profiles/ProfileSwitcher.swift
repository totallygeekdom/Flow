import SwiftUI

/// The running profile's avatar at the foot of the sidebar, opening the way to switch, add or
/// manage profiles. Android puts it in the top bar, and it shows with one profile too, so the
/// feature can be found.
struct ProfileSwitcherButton: View {
    let openSettings: (_ page: String?) -> Void
    let add: () -> Void
    private let model = ProfilesModel.shared
    @State private var isOpen = false
    /// Android's "Settings in profile menu" (default: off).
    @AppStorage("settingsInProfileMenu") private var settingsInMenu = false

    init(openSettings: @escaping (String?) -> Void, add: @escaping () -> Void) {
        self.openSettings = openSettings
        self.add = add
    }

    var body: some View {
        if let current = model.current {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 8) {
                    ProfileAvatar(profile: current, size: 28)
                    Text(current.displayName).lineLimit(1)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(10)
            .tooltip(settingsInMenu ? "Switch profile or open settings" : "Switch profile")
            .accessibilityLabel("Profile: \(current.displayName). Switch profile")
            .popover(isPresented: $isOpen, arrowEdge: .trailing) { menu(current) }
        }
    }

    private func menu(_ current: ProfileItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Profiles").font(.headline).padding(.bottom, 4)
            HStack(spacing: 10) {
                ProfileAvatar(profile: current)
                VStack(alignment: .leading) {
                    Text(current.displayName)
                    Text("In use").font(.caption).foregroundStyle(.secondary)
                }
            }
            let others = model.profiles.filter { $0.id != current.id }
            if !others.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(others) { profile in
                            row {
                                ProfileAvatar(profile: profile, size: 32)
                                Text(profile.displayName)
                            } action: {
                                Task { await model.switchTo(profile.id) }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
                .fixedSize(horizontal: false, vertical: others.count < 7)
            }
            Divider()
            row {
                Label(model.isAtLimit ? "You can have up to \(model.maxProfiles) profiles" : "Add profile",
                      systemImage: "person.badge.plus")
            } action: { add() }
            .disabled(model.isAtLimit)
            row { Label("Manage profiles", systemImage: "person.2") } action: { openSettings("profiles") }
            if settingsInMenu {
                row { Label("Settings", systemImage: "gearshape") } action: { openSettings(nil) }
            }
            Text("Profiles keep feeds, history and settings apart. They are not locked, so anyone using this Mac can switch.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .padding(14)
        .frame(width: 270)
    }

    private func row(@ViewBuilder content: () -> some View, action: @escaping () -> Void) -> some View {
        Button {
            isOpen = false
            action()
        } label: {
            HStack(spacing: 10) {
                content()
                Spacer()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Covers the window while Flow gets ready to relaunch as another profile.
struct ProfileSwitchingCover: View {
    private let model = ProfilesModel.shared

    var body: some View {
        if let target = model.switchingTo {
            VStack(spacing: 20) {
                ProfileAvatar(profile: target, size: 96)
                Text("Switching to \(target.displayName)").font(.title2)
                ProgressView()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
        }
    }
}

/// Says what a delete, a photo or a switch that didn't happen did, in the front tab only.
struct ProfileMessage: ViewModifier {
    @Environment(AppState.self) private var appState
    private let model = ProfilesModel.shared

    func body(content: Content) -> some View {
        content.alert(model.message ?? "", isPresented: Binding(
            get: { model.message != nil && AppTabs.shared.front === appState },
            set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}
