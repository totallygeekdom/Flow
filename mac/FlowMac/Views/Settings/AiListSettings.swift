import SwiftUI

/// Android's "AI content" group. The AI music filter comes with music mode.
struct AiListSection: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage("aiListBlockEnabled") private var block = false
    @AppStorage("aiListWarnEnabled") private var warn = false
    @AppStorage("aiListSourceUrl", store: .standard) private var sourceUrl = ""
    @AppStorage("aiListSourceKey", store: .standard) private var sourceKey = ""
    @State private var showsHidden = false
    @State private var showsSource = false

    var body: some View {
        let state = library.aiList.state
        Section {
            SettingToggle(IntegrationsSettings.aiBlock, isOn: $block)
            SettingToggle(IntegrationsSettings.aiWarn, isOn: $warn)
            if block || warn {
                LabeledContent("List") { Text(status(state)) }
            }
            if block {
                LabeledContent {
                    Button("Show…") { showsHidden = true }.clickable()
                } label: {
                    SettingLabel(IntegrationsSettings.aiHidden)
                    Text(hidden(state)).font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent {
                Button(SharedAiList.sourceHost(url: sourceUrl, key: sourceKey).isEmpty
                       ? "Flow" : SharedAiList.sourceHost(url: sourceUrl, key: sourceKey)) { showsSource = true }
                    .clickable()
            } label: {
                SettingLabel(IntegrationsSettings.aiSource)
            }
            LabeledContent {
                Link("Open", destination: URL(string: "https://aisloplist.com")!).clickable()
            } label: {
                SettingLabel(IntegrationsSettings.aiAttribution)
                Text("CC BY-NC 4.0").font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("AI content")
        } footer: {
            Text("Downloads public lists once a day. Nothing is sent.")
        }
        .sheet(isPresented: $showsHidden) { AiHiddenSheet() }
        .sheet(isPresented: $showsSource) { AiListSourceSheet() }
    }

    private func status(_ state: SharedAiList.State) -> String {
        guard let count = state.channelCount, let updated = state.updatedAt else { return "Not downloaded yet" }
        let when = Date.now.timeIntervalSince(updated) < 60
            ? "just now" : updated.formatted(.relative(presentation: .named))
        return "\(count.formatted()) channels, updated \(when)"
    }

    private func hidden(_ state: SharedAiList.State) -> String {
        guard let since = state.hiddenSince else { return "Nothing hidden yet" }
        let channels = state.hiddenCount == 1 ? "1 channel" : "\(state.hiddenCount.formatted()) channels"
        return "\(channels) since \(since.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

/// The channels the filter hid, each with a way to show it again, and a fresh count.
private struct AiHiddenSheet: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let state = library.aiList.state
        VStack(alignment: .leading, spacing: 8) {
            Text("Hidden for you").font(.title3.bold())
            if let since = state.hiddenSince {
                Text(state.hiddenCount == 1 ? "1 channel" : "\(state.hiddenCount.formatted()) channels").font(.headline)
                Text("Counted since \(since.formatted(.dateTime.day().month(.abbreviated)))").foregroundStyle(.secondary)
                List(state.hidden) { channel in
                    HStack {
                        Text(channel.name.isEmpty ? channel.id : channel.name).lineLimit(1)
                        Spacer()
                        Button("Show") { library.aiList.allow(id: channel.id, name: channel.name, handle: nil) }
                            .clickable()
                    }
                }
                .frame(height: 260)
            } else {
                Text("Nothing hidden yet")
            }
            HStack {
                Button("Reset") { library.aiList.resetHidden() }
                    .disabled(state.hiddenSince == nil)
                    .clickable()
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400, alignment: .leading)
    }
}

/// Another server that publishes the list, and its public key if it signs with its own.
private struct AiListSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var url = UserDefaults.standard.string(forKey: "aiListSourceUrl") ?? ""
    @State private var key = UserDefaults.standard.string(forKey: "aiListSourceKey") ?? ""
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("List source").font(.title3.bold())
            Text("Use another server that publishes the list, such as one you host. Leave the URL empty to use Flow's.")
                .fixedSize(horizontal: false, vertical: true)
            TextField("Server URL", text: $url, prompt: Text("https://"))
            TextField("Public key (optional)", text: $key, axis: .vertical).lineLimit(1...4)
            Text(invalid ? "Enter an https URL and, if given, a valid Ed25519 public key"
                 : "Only needed when the server signs the list with its own key")
                .font(.caption)
                .foregroundStyle(invalid ? Color.red : Color.secondary)
            HStack {
                Button("Use Flow's") { save(url: "", key: "") }.clickable()
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(url: url, key: key) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onChange(of: url) { invalid = false }
        .onChange(of: key) { invalid = false }
    }

    private func save(url: String, key: String) {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SharedAiList.isValidSource(url: url, key: key) else {
            invalid = true
            return
        }
        UserDefaults.standard.set(url.isEmpty ? "" : url, forKey: "aiListSourceUrl")
        UserDefaults.standard.set(url.isEmpty ? "" : key, forKey: "aiListSourceKey")
        dismiss()
    }
}
