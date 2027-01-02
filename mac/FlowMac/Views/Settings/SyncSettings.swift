import SwiftUI
import FlowCore

extension SettingsPage {
    static let linkedDevices = SettingsPage(
        id: "linkedDevices", title: "Linked devices", symbol: "laptopcomputer.and.iphone",
        settings: [SyncSettings.link, SyncSettings.automatic, SyncSettings.syncNow, SyncSettings.consent, SyncSettings.leave]
    ) { SyncSettings() }
}

/// Android's Linked devices screen, for a Mac that joins a group on this network,
/// on a Flow sync server or in a WebDAV folder.
struct SyncSettings: View {
    static let link = SettingInfo("Link your phone", "Show a code for a linked device to scan", keywords: ["sync", "pair", "webdav", "server"])
    static let automatic = SettingInfo("Sync automatically", "On open, after changes, every hour and when your devices meet")
    static let syncNow = SettingInfo("Sync now")
    static let consent = SettingInfo("Playback from this device", "Whether a linked device may play on this Mac and control it",
                                     keywords: ["play on", "handoff", "remote"])
    static let leave = SettingInfo("Leave the group", keywords: ["unlink"])

    @Environment(SyncModel.self) private var sync
    @AppStorage("syncAutomatically") private var isAutomatic = true
    @State private var confirmsLeave = false
    @State private var user = ""
    @State private var password = ""

    var body: some View {
        @Bindable var sync = sync
        Form {
            if sync.isLinked {
                linked
            } else {
                Section("Keep your devices in sync") {
                    Text("Watch history, playlists, likes and subscriptions stay the same on your phone and this Mac. End-to-end encrypted.")
                    Text("On your phone, open Flow > Settings > Linked devices. If it isn't in a group yet, create one on a Flow sync server or in a WebDAV folder to sync from anywhere, or on this network to sync over your Wi-Fi only. Then choose Add a device and scan the code shown here, with both on the same Wi-Fi.")
                        .foregroundStyle(.secondary)
                    Button(Self.link.title) { Task { await sync.pair() } }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                }
            }
            if let message = sync.message {
                Section { Text(message).foregroundStyle(.secondary) }
            }
        }
        .task {
            while !Task.isCancelled {
                await sync.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .sheet(item: $sync.pairing, onDismiss: { sync.cancelPairing() }) { _ in PairingSheet() }
        .confirmationDialog("Leave the group?", isPresented: $confirmsLeave) {
            Button("Leave the group", role: .destructive) { Task { await sync.leave() } }
        } message: {
            Text("This Mac leaves the group and deletes its sync keys. Your library stays, and your other devices keep everything. To link it again, pair it as a new device.")
        }
    }

    @ViewBuilder private var linked: some View {
        if sync.isRemoved {
            Section("This Mac was removed") {
                Text("This Mac is no longer in the group, so it stopped syncing. Forget the group here to link it again.")
                Button("Forget the group") { Task { await sync.leave() } }
            }
        } else {
            Section("Devices") {
                ForEach(sync.devices) { device in
                    LabeledContent(device.name.isEmpty ? "Unnamed device" : device.name, value: device.platform.capitalized)
                    Picker(Self.consent.title, selection: Binding(
                        get: { sync.consent[device.id] ?? "ask" },
                        set: { answer in Task { await sync.setConsent(device.id, answer) } }
                    )) {
                        Text("Ask each time").tag("ask")
                        Text("Allowed").tag("allowed")
                        Text("Not allowed").tag("declined")
                    }
                }
                LabeledContent("Last synced") {
                    if let date = sync.lastSynced {
                        Text(date, format: .relative(presentation: .named))
                    } else {
                        Text("Not yet")
                    }
                }
            }
            if sync.needsLogin {
                Section("The folder refused the login") {
                    Text("Nothing is sent to the folder until you enter its user name and password again.")
                    TextField("User name", text: $user)
                        .textContentType(.username)
                    SecureField("Password", text: $password)
                    Button("Save login") {
                        Task { await sync.updateLogin(user: user, password: password) }
                    }
                    .disabled(user.isEmpty || password.isEmpty)
                }
            }
            Section {
                if let server = sync.server {
                    LabeledContent("Flow server") {
                        Text(server).textSelection(.enabled)
                    }
                }
                if let folder = sync.folder {
                    LabeledContent("WebDAV folder") {
                        Text(folder).textSelection(.enabled)
                    }
                }
                SettingToggle(Self.automatic, isOn: Binding(get: { isAutomatic }, set: { sync.setAutomatic($0) }))
                Button(sync.isSyncing ? "Syncing…" : Self.syncNow.title) { Task { await sync.syncNow() } }
                    .disabled(sync.isSyncing)
                Button(Self.leave.title, role: .destructive) { confirmsLeave = true }
            }
        }
    }
}

/// The code to scan, then the digits to compare, as Android's pairing sheet.
private struct PairingSheet: View {
    @Environment(SyncModel.self) private var sync

    var body: some View {
        VStack(spacing: 16) {
            if let digits = sync.pairing?.digits {
                Text("Does your phone show the same number?").font(.headline)
                Text(digits).font(.system(size: 40, weight: .semibold, design: .monospaced))
                HStack {
                    Button("They're different") { sync.confirm(false) }
                        .buttonStyle(.glass)
                    Button("They match") { sync.confirm(true) }
                        .buttonStyle(.glassProminent)
                }
                .buttonBorderShape(.capsule)
            } else if let code = sync.pairing?.code, let image = PairingQR.image(for: code) {
                Text("Scan this with your phone").font(.headline)
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 280, height: 280)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                Text("Both devices need to be on the same Wi-Fi.").foregroundStyle(.secondary)
            } else {
                ProgressView("Getting a code…")
            }
            Button("Cancel") { sync.cancelPairing() }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(minWidth: 360)
    }
}
