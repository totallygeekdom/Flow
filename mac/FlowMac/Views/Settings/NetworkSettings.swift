import SwiftUI

extension SettingsPage {
    static let network = SettingsPage(
        id: "network", title: "Network", symbol: "network",
        settings: [NetworkSettings.streamClient, NetworkSettings.server, NetworkSettings.serverUse]
    ) { NetworkSettings() }
}

/// Android's "Network" page. Its proxy isn't here: the video player only follows the Mac's own
/// proxy, set in System Settings, so one set inside Flow would leave video connecting directly.
struct NetworkSettings: View {
    static let streamClient = SettingInfo("Stream client", "Flow asks this client for videos first",
                                          keywords: ["player client", "visionos", "android vr", "buffering"])

    static let server = SettingInfo("Invidious or Piped server", keywords: [
        "invidious", "piped", "instance", "server", "blocked network", "private", "front end",
    ])
    static let serverUse = SettingInfo("Use it", keywords: ["invidious", "piped", "instance", "fallback"])

    @AppStorage("stream_client", store: .standard) private var client = "automatic"
    @AppStorage("video_instance_url") private var serverURL = ""
    @AppStorage("video_instance_kind") private var serverKind = "invidious"
    @AppStorage("video_instance_use") private var serverUse = "fallback"
    @State private var editingServer = false

    var body: some View {
        Form {
            Section {
                SettingPicker(Self.streamClient, selection: $client) {
                    Text("Automatic").tag("automatic")
                    Text("visionOS").tag("visionos")
                    Text("visionOS Experimental").tag("visionos_experimental")
                    Text("TV Simply").tag("tv_simply")
                    Text("Android VR (often stops a minute in)").tag("android_vr")
                }
            } header: {
                Text("Video streams")
            } footer: {
                Text("If this client fails, Flow tries the others in its usual order.")
            }
            Section {
                LabeledContent {
                    Button(serverURL.isEmpty ? "Not set" : String(serverURL.split(separator: "://").last ?? "")) {
                        editingServer = true
                    }
                } label: {
                    SettingLabel(Self.server)
                }
                .id(Self.server.title)
                if !serverURL.isEmpty {
                    SettingPicker(Self.serverUse, selection: $serverUse) {
                        Text("If YouTube fails").tag("fallback")
                        Text("Always first").tag("first")
                    }
                }
            } header: {
                Text("Your own server")
            } footer: {
                Text("Plays videos, Shorts and downloads through this server when YouTube blocks your network. Its owner can see what you play through it.")
            }
            Section {
                Text("To use a proxy, set one for your network in System Settings. Flow and its video player both follow it.")
                    .foregroundStyle(.secondary)
                Link("Open Network settings", destination: URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)
            }
        }
        .sheet(isPresented: $editingServer) { VideoServerSheet() }
    }
}

/// Asks for your own Invidious or Piped server, and tries it with a video before saving it, as on Android.
private struct VideoServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("video_instance_url") private var savedURL = ""
    @AppStorage("video_instance_kind") private var savedKind = "invidious"

    @State private var address = UserDefaults.standard.string(forKey: "video_instance_url") ?? ""
    @State private var kind = UserDefaults.standard.string(forKey: "video_instance_kind") ?? "invidious"
    /// What was wrong with the address and kind being shown; editing either clears it.
    @State private var problem: String?
    @State private var checking = false
    @State private var attempt: Task<Void, Never>?

    private var url: String? { SharedEngine.serverAddress(address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Invidious or Piped server").font(.headline)
            Text("Enter a server you run or trust. Many public ones block apps, so Flow tries a video first.")
                .foregroundStyle(.secondary)
            Picker("Kind", selection: $kind) {
                Text("Invidious").tag("invidious")
                Text("Piped").tag("piped")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField(kind == "piped" ? "API address" : "Address", text: $address, prompt: Text("https://example.com"))
                .textFieldStyle(.roundedBorder)
                .disabled(checking)
            if !address.isEmpty && url == nil {
                Text("Enter an address like https://example.com").font(.caption).foregroundStyle(.red)
            } else if checking {
                Text("Trying a video…").font(.caption).foregroundStyle(.secondary)
            } else if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            HStack {
                if !savedURL.isEmpty {
                    Button("Remove", role: .destructive) { save(nil) }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(problem == nil ? "Try and save" : "Save anyway") {
                    if let url { problem == nil ? check(url) : save(url) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(url == nil || checking)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onChange(of: address) { problem = nil }
        .onChange(of: kind) { problem = nil }
        .onDisappear { attempt?.cancel() }
    }

    private func check(_ url: String) {
        checking = true
        let kind = kind
        attempt = Task {
            let found = await SharedEngine.serverProblem(url, kind: kind)
            if Task.isCancelled { return }
            checking = false
            if let found { problem = found } else { save(url) }
        }
    }

    private func save(_ url: String?) {
        savedURL = url ?? ""
        savedKind = kind
        dismiss()
    }
}
