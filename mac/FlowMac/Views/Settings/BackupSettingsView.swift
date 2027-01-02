import AppKit
import SwiftUI
import FlowCore
import UniformTypeIdentifiers

extension SettingsPage {
    static let backup = SettingsPage(
        id: "backup", title: "Backup & restore", symbol: "externaldrive",
        settings: [
            BackupSettingsView.masterBackup, BackupSettingsView.appDataBackup, BackupSettingsView.engineBackup,
            BackupSettingsView.newPipeExport, BackupSettingsView.historyExport, BackupSettingsView.playlistsExport,
            BackupSettingsView.importBackup, BackupSettingsView.frequency, BackupSettingsView.backupType,
            BackupSettingsView.folder, BackupSettingsView.lastRun,
        ] + AppImportKind.allCases.map(\.info)
    ) { BackupSettingsView() }
}

/// Settings > Backup & restore: save a backup, bring one in from Flow on Android, or back up on a schedule.
struct BackupSettingsView: View {
    static let importBackup = SettingInfo("Import from Android", keywords: ["master backup", "restore", "undo"])
    static let masterBackup = SettingInfo("Master Backup", "App data and the video engine in one file", keywords: ["export", "save"])
    static let appDataBackup = SettingInfo(
        "App Data Backup", "Your subscriptions, watch history, playlists, and settings", keywords: ["export", "json"])
    static let engineBackup = SettingInfo(
        "Engine Profile", "What the recommendations have learned about you", keywords: ["export", "brain", "taste"])
    static let newPipeExport = SettingInfo(
        "Export subscriptions (NewPipe format)", "A NewPipe JSON file. In NewPipe, use Import from previous export.",
        keywords: ["export", "newpipe", "json"])
    static let historyExport = SettingInfo(
        "Watch history", "Export as YouTube-history JSON (imports into LibreTube and Flow)",
        keywords: ["export", "takeout", "libretube", "json"])
    static let playlistsExport = SettingInfo(
        "Playlists", "Your playlists, Watch later, likes and Saved Shorts in one file Flow can import",
        keywords: ["export", "watch later", "liked", "zip"])
    static let frequency = SettingInfo("Schedule", keywords: ["automatic", "daily", "weekly", "monthly"])
    static let backupType = SettingInfo("Backup Type", keywords: ["automatic"])
    static let folder = SettingInfo("Backup Folder", keywords: ["automatic"])
    static let lastRun = SettingInfo("Last Backup", keywords: ["automatic", "back up now"])

    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @State private var importer = BackupImporter()
    @State private var choosingFile = false
    @State private var confirmingUndo = false
    @AppStorage("autoBackupFrequency", store: .standard) private var schedule = "NONE"
    @AppStorage("autoBackupType", store: .standard) private var type = BackupKind.appData.rawValue
    @AppStorage("autoBackupFolder", store: .standard) private var folderBookmark: Data?
    @AppStorage("autoBackupLastRun", store: .standard) private var lastBackup = 0.0
    @State private var isBackingUp = false
    @State private var exportError: String?
    /// What an export left out.
    @State private var exportNote: String?

    var body: some View {
        Form {
            Section {
                exportRow(Self.masterBackup, .master)
                exportRow(Self.appDataBackup, .appData)
                exportRow(Self.engineBackup, .engine)
            } header: {
                Text("Full backup")
            } footer: {
                Text("Your phone restores these in Flow's settings. It takes past searches, blocked channels, what the recommendations learned and, from a master backup, the Flow Recap statistics from the file, replacing its own. Downloads stay on this Mac, and saved YouTube playlists go without their video lists.")
                    .foregroundStyle(.secondary)
            }
            Section("Individual exports") {
                actionRow(Self.newPipeExport) { exportNewPipe() }
                actionRow(Self.historyExport) { exportHistory() }
                actionRow(Self.playlistsExport) { exportPlaylists() }
            }
            Section {
                LabeledContent {
                    Button("Choose Backup…") { choosingFile = true }
                        .disabled(importer.isWorking)
                } label: {
                    SettingLabel(Self.importBackup)
                }
                .id(Self.importBackup.title)
            } header: {
                Text("Import")
            } footer: {
                Text("On your phone, make a master backup in Flow's settings and copy the file to this Mac. You choose what to import before anything changes.")
                    .foregroundStyle(.secondary)
            }
            otherApps
            if let undoable = importer.undoable {
                LabeledContent("Last import", value: undoable.info.date.formatted(date: .abbreviated, time: .shortened))
                Button("Undo Last Import…", role: .destructive) { confirmingUndo = true }
                    .disabled(importer.isWorking)
            }
            automaticBackups
        }
        // Over the page, so it shows wherever you've scrolled to.
        .safeAreaInset(edge: .bottom) {
            if let progress = importer.progress {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(progress)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 8)
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.zip, .json]) { result in
            switch result {
            case .success(let url): Task { await importer.open(url) }
            case .failure(let error): importer.errorMessage = error.localizedDescription
            }
        }
        .sheet(item: $importer.opened) { opened in
            BackupImportSheet(importer: importer, opened: opened)
        }
        .alert("Export", isPresented: Binding(get: { exportNote != nil }, set: { if !$0 { exportNote = nil } })) {} message: {
            Text(exportNote ?? "")
        }
        .alert("Backup failed", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {} message: {
            Text(exportError ?? "")
        }
        .confirmationDialog("Undo the last import?", isPresented: $confirmingUndo, presenting: importer.undoable) { _ in
            Button("Undo Import", role: .destructive) {
                Task { await importer.undo(library: library, player: playerController) }
            }
        } message: { undoable in
            let parts = undoable.info.parts.map(\.title) + (undoable.searchHistory == nil ? [] : ["Past searches"])
            Text("These go back to how they were before it, losing any changes since: \(parts.formatted()).")
        }
        .alert("Import Data", isPresented: Binding(
            get: { importer.appSummary != nil }, set: { if !$0 { importer.appSummary = nil } })
        ) {} message: {
            Text(importer.appSummary ?? "")
        }
        // While the sheet is open it shows its own errors.
        .alert("Backup", isPresented: errorShown(when: importer.opened == nil)) {} message: {
            Text(importer.errorMessage ?? "")
        }
    }

    /// Android's Import Data page, grouped by the app you're moving from.
    private var otherApps: some View {
        ForEach(AppImportSource.allCases) { source in
            Section {
                ForEach(source.kinds) { kind in
                    LabeledContent {
                        Button("Choose File…") { choose(kind) }
                            .disabled(importer.isWorking)
                    } label: {
                        SettingLabel(kind.info)
                    }
                    .id(kind.info.title)
                }
            } header: {
                Text("Import from \(source.rawValue)")
            } footer: {
                if source == .freeTube {
                    Text("These add to what's on this Mac and replace nothing. Music is left out for now.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func choose(_ kind: AppImportKind) {
        let panel = NSOpenPanel()
        panel.message = kind.info.summary ?? ""
        panel.allowsMultipleSelection = kind.takesSeveralFiles
        if !kind.fileTypes.isEmpty { panel.allowedContentTypes = kind.fileTypes }
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return }
        Task { await importer.runImport(kind, urls: panel.urls, library: library) }
    }

    private func exportRow(_ info: SettingInfo, _ kind: BackupKind) -> some View {
        actionRow(info) { export(kind) }
    }

    private func actionRow(_ info: SettingInfo, action: @escaping () -> Void) -> some View {
        LabeledContent {
            Button("Export…", action: action)
                .disabled(isBackingUp)
        } label: {
            SettingLabel(info)
        }
        .id(info.title)
    }

    private var automaticBackups: some View {
        Section {
            SettingPicker(Self.frequency, selection: $schedule) {
                Text("None").tag("NONE")
                Text("Daily").tag("DAILY")
                Text("Weekly").tag("WEEKLY")
                Text("Monthly").tag("MONTHLY")
            }
            SettingPicker(Self.backupType, selection: $type) {
                Text("App Data").tag(BackupKind.appData.rawValue)
                Text("Engine Profile").tag(BackupKind.engine.rawValue)
                Text("Master Backup").tag(BackupKind.master.rawValue)
            }
            LabeledContent {
                Text(folderBookmark.flatMap { AutoBackup.folder(from: $0) }?.lastPathComponent ?? "No folder selected")
                Button("Pick Folder…") { pickFolder() }
            } label: {
                SettingLabel(Self.folder)
            }
            .id(Self.folder.title)
            LabeledContent {
                Text(lastBackup > 0
                    ? Date(timeIntervalSince1970: lastBackup).formatted(date: .abbreviated, time: .shortened)
                    : "No backup yet")
                Button("Back Up Now") { backUpNow() }
                    .disabled(folderBookmark == nil || isBackingUp)
            } label: {
                SettingLabel(Self.lastRun)
            }
            .id(Self.lastRun.title)
        } header: {
            Text("Automated Backups")
        } footer: {
            Text("Each backup replaces the previous one in the folder. A scheduled one is made while Flow is open.")
                .foregroundStyle(.secondary)
        }
    }

    private func export(_ kind: BackupKind) {
        save(as: kind.fileName(at: .now)) { try await BackupExporter.data(kind, library: library.data) }
    }

    private func exportNewPipe() {
        save(as: "newpipe_subscriptions_\(Self.stamp).json") {
            let export = SubscriptionsModel.newPipeExport(library.data.subscriptions)
            if export.skipped > 0 {
                exportNote = export.skipped == 1
                    ? "Exported, but 1 channel without a channel ID was left out"
                    : "Exported, but \(export.skipped) channels without a channel ID were left out"
            }
            return Data(export.json.utf8)
        }
    }

    private func exportHistory() {
        save(as: "flow-watch-history.json") { try BackupExport(library: library.data).watchHistoryTakeout() }
    }

    private func exportPlaylists() {
        _ = PlaylistFiles.saveAll(library.exportablePlaylists, named: "flow_playlists_\(Self.stamp).zip")
    }

    /// Android ends these file names with the time in milliseconds.
    private static var stamp: Int64 { Int64(Date.now.timeIntervalSince1970 * 1000) }

    private func save(as name: String, _ contents: @escaping @MainActor () async throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work { try await contents().write(to: url, options: .atomic) }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work { try AutoBackup.choose(url) }
    }

    private func backUpNow() {
        work { try await AutoBackup.run(library.data) }
    }

    private func work(_ job: @escaping @MainActor () async throws -> Void) {
        isBackingUp = true
        Task {
            do { try await job() } catch { exportError = error.localizedDescription }
            isBackingUp = false
        }
    }

    private func errorShown(when active: Bool) -> Binding<Bool> {
        Binding(get: { active && importer.errorMessage != nil }, set: { if !$0 { importer.errorMessage = nil } })
    }
}

/// Lets you pick what to import, then says what happened.
struct BackupImportSheet: View {
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @Environment(\.dismiss) private var dismiss
    let importer: BackupImporter
    let opened: BackupImporter.Opened

    @State private var parts: Set<BackupPart> = []
    @State private var mode = BackupMode.add
    @State private var confirmingReplace = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let report = importer.report {
                    results(report)
                } else {
                    choices
                }
            }
            .formStyle(.grouped)
            HStack {
                if importer.isWorking { ProgressView().controlSize(.small) }
                if let message = importer.errorMessage {
                    Text(message).font(.callout).foregroundStyle(.red)
                }
                Spacer()
                if importer.report != nil {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Import") {
                        if mode == .replace, parts.contains(where: \.isInLibrary) { confirmingReplace = true } else { start() }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(parts.isEmpty)
                }
            }
            .disabled(importer.isWorking)
            .padding()
        }
        .frame(width: 440, height: 520)
        .interactiveDismissDisabled(importer.isWorking)
        .onAppear {
            importer.errorMessage = nil
            // Start with everything that only adds. Settings, and recommendations this Mac has
            // already learned, would be overwritten, so those wait for you to tick them.
            parts = Set(BackupPart.allCases.filter { opened.count($0) > 0 && $0 != .settings })
            if library.totalInteractions > 0 { parts.remove(.recommendations) }
            if opened.hasRecapHere { parts.remove(.recap) }
        }
        .onDisappear { importer.errorMessage = nil }
        .confirmationDialog("Replace what's on this Mac?", isPresented: $confirmingReplace) {
            Button("Replace", role: .destructive) { start() }
        } message: {
            Text("The library parts you ticked are emptied first, then filled from the backup. You can undo the import afterwards.")
        }
    }

    private func start() {
        importer.errorMessage = nil
        Task { await importer.run(opened, parts: parts, mode: mode, library: library, player: playerController) }
    }

    @ViewBuilder private var choices: some View {
        Section("Library") {
            ForEach(BackupPart.allCases.filter(\.isInLibrary)) { part in
                toggle(part, detail: opened.count(part).formatted()
                    + (part == .subscriptions && opened.backup.groupsJSON != nil
                        ? " + \(opened.backup.appData.subscriptionGroups?.count ?? 0) groups" : ""))
            }
            Picker("Items already on this Mac", selection: $mode) {
                Text("Keep and add to them").tag(BackupMode.add)
                Text("Replace them").tag(BackupMode.replace)
            }
        }
        Section {
            toggle(.recommendations, detail: opened.count(.recommendations) == 0 ? "None" : "")
            toggle(.recap, detail: opened.count(.recap) == 0 ? "None" : "")
            toggle(.settings, detail: opened.count(.settings).formatted())
        } header: {
            Text("Always replaced")
        } footer: {
            Text("Recommendations replaces what this Mac has learned (\(library.totalInteractions) videos so far). Flow Recap statistics replaces this Mac's watching statistics. Settings changes the ones both apps have.")
                .foregroundStyle(.secondary)
        }
        if !opened.contents.skipped.isEmpty {
            Section("Can't be imported yet") {
                Text(opened.contents.skipped.formatted()).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func results(_ report: BackupImporter.Report) -> some View {
        Section("Imported") {
            ForEach(BackupPart.allCases.filter { report.added[$0] != nil }) { part in
                LabeledContent(part.title, value: "\(report.added[part] ?? 0) new")
            }
            ForEach(report.replaced) { part in
                LabeledContent(part.title, value: "Replaced")
            }
        }
        if !report.skipped.isEmpty {
            Section("Skipped") { Text(report.skipped.formatted()).foregroundStyle(.secondary) }
        }
        Section {
            Text("To take this back, use Undo Last Import in Settings > Backup & restore.").foregroundStyle(.secondary)
        }
    }

    private func toggle(_ part: BackupPart, detail: String) -> some View {
        Toggle(isOn: Binding(
            get: { parts.contains(part) },
            set: { if $0 { parts.insert(part) } else { parts.remove(part) } }
        )) {
            HStack {
                Text(part.title)
                Spacer()
                Text(detail).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .disabled(opened.count(part) == 0)
    }
}
