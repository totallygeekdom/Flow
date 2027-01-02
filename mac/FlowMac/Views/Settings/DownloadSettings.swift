import FlowCore
import AppKit
import SwiftUI

extension SettingsPage {
    static let downloads = SettingsPage(
        id: "downloads", title: "Downloads", symbol: "arrow.down.circle",
        settings: [
            DownloadSettings.locationInfo, DownloadSettings.qualityInfo, DownloadSettings.codecInfo, DownloadSettings.askInfo,
            DownloadSettings.styleInfo, DownloadSettings.wifiInfo, DownloadSettings.subtitleInfo, DownloadSettings.notificationsInfo,
            DownloadSettings.additionsInfo, DownloadSettings.openedInfo, DownloadSettings.channelsInfo,
            DownloadSettings.storageInfo, DownloadSettings.confirmInfo, DownloadSettings.concurrentInfo,
            DownloadSettings.threadsInfo, DownloadSettings.findInfo, DownloadSettings.artworkInfo,
        ]
    ) { DownloadSettings() }
}

/// Settings > Downloads, with Android's options and starting values.
struct DownloadSettings: View {
    static let artworkInfo = SettingInfo("Artwork cache", "Thumbnails and other pictures", keywords: ["cache", "storage", "clear"])
    static let qualityInfo = SettingInfo("Download quality", "Selected first when you download")
    static let codecInfo = SettingInfo(
        "Default download codec",
        DownloadCodec.playsAV1
            ? "Auto takes H.264 where there is one, and AV1 above 1080p"
            : "This Mac can't play AV1, so downloads are H.264, up to 1080p")
    static let askInfo = SettingInfo("Ask every time", "When off, Download uses your download quality")
    static let styleInfo = SettingInfo("Download menu style", "Classic shows every quality on one screen. Compact has an editable title, menus and a connection count")
    static let wifiInfo = SettingInfo("Download over Wi-Fi only", "Holds downloads on an iPhone hotspot or another metered network")
    static let subtitleInfo = SettingInfo("Subtitle file", "Save captions in your subtitle language beside videos downloaded without the menu")
    static let notificationsInfo = SettingInfo("Download notifications")
    static let additionsInfo = SettingInfo("Download new items in downloaded playlists", "Videos you add are saved for offline too")
    static let openedInfo = SettingInfo("Download videos you open", "Uses your default quality")
    static let channelsInfo = SettingInfo("Download new uploads", "From the channels below, as they appear")
    static let storageInfo = SettingInfo("Storage summary", "Show the space used and free at the top of Downloads")
    static let confirmInfo = SettingInfo("Ask before deleting", "Swipe to delete skips this")
    static let concurrentInfo = SettingInfo("Downloads at once")
    static let threadsInfo = SettingInfo("Connections per download")
    static let locationInfo = SettingInfo("Download location")
    static let findInfo = SettingInfo("Find earlier downloads", "Add videos in the download folders that aren't listed")

    @Environment(DownloadManager.self) private var downloads
    @Environment(LibraryModel.self) private var library
    @AppStorage("autoDownloadPlaylistAdditions", store: .standard) private var playlistAdditions = false
    @AppStorage("autoDownloadOpenedVideos", store: .standard) private var opened = "OFF"
    @AppStorage("channelAutoDownloadEnabled", store: .standard) private var channelsOn = false
    @AppStorage("channelAutoDownloadQuality", store: .standard) private var channelQuality = "SAME_AS_DOWNLOADS"
    @AppStorage("channelAutoDownloadShorts", store: .standard) private var channelShorts = false
    @AppStorage("channelAutoDownloadWifiOnly", store: .standard) private var channelWifiOnly = true
    @State private var chosen = Set(UserDefaults.profile.stringArray(forKey: "autoDownloadChannels") ?? [])
    @AppStorage("defaultDownloadQuality", store: .standard) private var quality = "720p"
    @AppStorage("downloadAskEveryTime", store: .standard) private var askEveryTime = true
    @AppStorage("downloadDialogStyle", store: .standard) private var menuStyle = "FULL"
    @AppStorage(DownloadCodec.key, store: .standard) private var codec = "Auto"
    @AppStorage("downloadOverWifiOnly", store: .standard) private var wifiOnly = false
    @AppStorage("downloadSubtitleFile", store: .standard) private var subtitleFile = false
    @AppStorage("notifDownloadsEnabled", store: .standard) private var notifications = true
    @AppStorage("downloadsStorageCard", store: .standard) private var storageCard = true
    @AppStorage("downloadsConfirmDelete", store: .standard) private var confirmDelete = true
    @AppStorage("concurrentDownloads", store: .standard) private var concurrent = 3
    @AppStorage("downloadThreads", store: .standard) private var threads = 3
    @AppStorage(DownloadFolder.pathKey, store: .standard) private var chosenPath = ""
    @State private var findResult: String?
    @AppStorage(ImageCache.key, store: .standard) private var artworkLimit = 0
    @State private var artworkUsed = 0

    var body: some View {
        Form {
            Section("Storage") {
                LabeledContent {
                    Text(chosenPath.isEmpty ? DownloadFolder.standard.path : chosenPath)
                        .lineLimit(1).truncationMode(.middle)
                } label: {
                    SettingLabel(Self.locationInfo)
                }
                .id(Self.locationInfo.title)
                HStack {
                    Button("Choose Folder…") { choose() }
                    Button("Downloads Folder") { chosenPath = DownloadFolder.downloads.path }
                    Button("Default") { DownloadFolder.useDefault(); chosenPath = "" }
                        .disabled(chosenPath.isEmpty)
                }
            }
            Section("Download defaults") {
                SettingPicker(Self.qualityInfo, selection: $quality) {
                    ForEach([2160, 1440, 1080, 720, 480, 360, 240, 144], id: \.self) { Text(verbatim: "\($0)p").tag("\($0)p") }
                }
                SettingPicker(Self.codecInfo, selection: $codec) {
                    Text("Auto").tag("Auto")
                    Text("H.264").tag("H.264")
                    if DownloadCodec.playsAV1 { Text("AV1").tag("AV1") }
                }
                SettingToggle(Self.askInfo, isOn: $askEveryTime)
                SettingPicker(Self.styleInfo, selection: $menuStyle) {
                    Text("Classic").tag("FULL")
                    Text("Compact").tag("COMPACT")
                }
                SettingToggle(Self.wifiInfo, isOn: $wifiOnly)
                SettingToggle(Self.subtitleInfo, isOn: $subtitleFile)
                SettingToggle(Self.notificationsInfo, isOn: $notifications)
            }
            Section("Automatic downloads") {
                SettingToggle(Self.additionsInfo, isOn: $playlistAdditions)
                SettingPicker(Self.openedInfo, selection: $opened) {
                    Text("Off").tag("OFF")
                    Text("On Wi-Fi").tag("WIFI")
                    Text("Always").tag("ALWAYS")
                }
            }
            Section("New uploads from channels") {
                SettingToggle(Self.channelsInfo, isOn: $channelsOn)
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
                                    UserDefaults.profile.set(chosen.sorted(), forKey: "autoDownloadChannels")
                                }))
                        }
                    }
                }
            }
            Section("Cache") {
                SettingPicker(Self.artworkInfo, selection: $artworkLimit) {
                    Text("Automatic").tag(0)
                    Text("100 MB").tag(100)
                    Text("200 MB").tag(200)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
                LabeledContent("In use", value: ByteCountFormatter.string(fromByteCount: Int64(artworkUsed), countStyle: .file))
                Button("Clear") {
                    ImageCache.clear()
                    artworkUsed = ImageCache.used
                }
                .disabled(artworkUsed == 0)
                .clickable()
            }
            Section("Downloads screen") {
                SettingToggle(Self.storageInfo, isOn: $storageCard)
                SettingToggle(Self.confirmInfo, isOn: $confirmDelete)
            }
            Section("Library") {
                LabeledContent {
                    Button(downloads.isSearchingFiles ? "Searching…" : "Search") {
                        Task {
                            let found = await downloads.findEarlier()
                            findResult = found > 0 ? DownloadsView.found(found)
                                : "No downloads from an earlier install were found"
                        }
                    }
                    .disabled(downloads.isSearchingFiles)
                    .clickable()
                } label: {
                    SettingLabel(Self.findInfo)
                    if let findResult { Text(findResult) }
                }
                .id(Self.findInfo.title)
            }
            Section("Performance") {
                Stepper(value: $concurrent, in: 1...5) {
                    SettingLabel(Self.concurrentInfo)
                    Text("\(concurrent)")
                }
                .id(Self.concurrentInfo.title)
                Stepper(value: $threads, in: 1...8) {
                    SettingLabel(Self.threadsInfo)
                    Text("\(threads)")
                }
                .id(Self.threadsInfo.title)
            }
        }
        .onAppear { artworkUsed = ImageCache.used }
        .onChange(of: artworkLimit) {
            ImageCache.apply()
            artworkUsed = ImageCache.used
        }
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
