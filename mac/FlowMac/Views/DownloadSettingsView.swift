import AppKit
import SwiftUI

/// Settings > Downloads, with Android's options and starting values.
struct DownloadSettingsView: View {
    @Environment(DownloadManager.self) private var downloads
    @Environment(LibraryModel.self) private var library
    @AppStorage("autoDownloadPlaylistAdditions") private var playlistAdditions = false
    @AppStorage("autoDownloadOpenedVideos") private var opened = "OFF"
    @AppStorage("channelAutoDownloadEnabled") private var channelsOn = false
    @AppStorage("channelAutoDownloadQuality") private var channelQuality = "SAME_AS_DOWNLOADS"
    @AppStorage("channelAutoDownloadShorts") private var channelShorts = false
    @AppStorage("channelAutoDownloadWifiOnly") private var channelWifiOnly = true
    @State private var chosen = Set(UserDefaults.standard.stringArray(forKey: "autoDownloadChannels") ?? [])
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
            Section("Automatic downloads") {
                Toggle(isOn: $playlistAdditions) {
                    Text("Download new items in downloaded playlists")
                    Text("Videos you add are saved for offline too")
                }
                Picker(selection: $opened) {
                    Text("Off").tag("OFF")
                    Text("On Wi-Fi").tag("WIFI")
                    Text("Always").tag("ALWAYS")
                } label: {
                    Text("Download videos you open")
                    Text("Uses your default quality")
                }
            }
            Section("New uploads from channels") {
                Toggle(isOn: $channelsOn) {
                    Text("Download new uploads")
                    Text("From the channels below, as they appear")
                }
                if channelsOn {
                    Picker("Quality", selection: $channelQuality) {
                        ForEach(DownloadBatchQuality.allCases) {
                            Text($0 == .SAME_AS_DOWNLOADS ? "Same as download quality" : $0.label(yourQuality: quality)).tag($0.rawValue)
                        }
                    }
                    Toggle(isOn: $channelShorts) {
                        Text("Include Shorts")
                        Text("Also download new Shorts")
                    }
                    Toggle(isOn: $channelWifiOnly) {
                        Text("Only on Wi-Fi")
                        Text("Waits for Wi-Fi before downloading")
                    }
                    DisclosureGroup("Channels, \(chosen.count) of \(library.data.subscriptions.count)") {
                        if library.data.subscriptions.isEmpty {
                            Text("Subscribe to a channel to choose it here").foregroundStyle(.secondary)
                        }
                        ForEach(library.data.subscriptions) { channel in
                            Toggle(channel.name, isOn: Binding(
                                get: { chosen.contains(channel.id) },
                                set: { on in
                                    if on { chosen.insert(channel.id) } else { chosen.remove(channel.id) }
                                    UserDefaults.standard.set(chosen.sorted(), forKey: "autoDownloadChannels")
                                }))
                        }
                    }
                }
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
