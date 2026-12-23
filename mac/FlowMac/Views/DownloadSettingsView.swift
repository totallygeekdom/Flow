import AppKit
import SwiftUI

/// Settings > Downloads, with Android's options and starting values.
struct DownloadSettingsView: View {
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("defaultDownloadQuality") private var quality = "720p"
    @AppStorage("downloadAskEveryTime") private var askEveryTime = true
    @AppStorage("downloadOverWifiOnly") private var wifiOnly = false
    @AppStorage("downloadSubtitleFile") private var subtitleFile = false
    @AppStorage("notifDownloadsEnabled") private var notifications = true
    @AppStorage("downloadsStorageCard") private var storageCard = true
    @AppStorage("downloadsConfirmDelete") private var confirmDelete = true
    @AppStorage("concurrentDownloads") private var concurrent = 3
    @AppStorage("downloadThreads") private var threads = 3
    @AppStorage(DownloadFolder.pathKey) private var chosenPath = ""

    var body: some View {
        Form {
            Section("Storage") {
                LabeledContent("Download location") {
                    Text((chosenPath.isEmpty ? DownloadFolder.standard.path : chosenPath))
                        .lineLimit(1).truncationMode(.middle)
                }
                HStack {
                    Button("Choose Folder…") { choose() }
                    Button("Downloads Folder") { chosenPath = DownloadFolder.downloads.path }
                    Button("Default") { DownloadFolder.useDefault(); chosenPath = "" }
                        .disabled(chosenPath.isEmpty)
                }
            }
            Section("Download defaults") {
                Picker(selection: $quality) {
                    ForEach([2160, 1440, 1080, 720, 480, 360, 240, 144], id: \.self) { Text(verbatim: "\($0)p").tag("\($0)p") }
                } label: {
                    Text("Download quality")
                    Text("Selected first when you download")
                }
                Toggle(isOn: $askEveryTime) {
                    Text("Ask every time")
                    Text("When off, Download uses your download quality")
                }
                Toggle("Download over Wi-Fi only", isOn: $wifiOnly)
                    .help("On a Mac this holds downloads on an iPhone hotspot or another metered network")
                Toggle(isOn: $subtitleFile) {
                    Text("Subtitle file")
                    Text("Save captions in your subtitle language beside videos downloaded without the menu")
                }
                Toggle("Download notifications", isOn: $notifications)
            }
            Section("Downloads screen") {
                Toggle(isOn: $storageCard) {
                    Text("Storage summary")
                    Text("Show the space used and free at the top of Downloads")
                }
                Toggle(isOn: $confirmDelete) {
                    Text("Ask before deleting")
                    Text("Swipe to delete skips this")
                }
            }
            Section("Performance") {
                Stepper("Downloads at once: \(concurrent)", value: $concurrent, in: 1...5)
                Stepper("Connections per download: \(threads)", value: $threads, in: 1...8)
            }
        }
        .formStyle(.grouped)
        .onChange(of: concurrent) { downloads.pump() }
        .onChange(of: wifiOnly) { downloads.pump() }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        DownloadFolder.choose(url)
        chosenPath = url.path
    }
}
