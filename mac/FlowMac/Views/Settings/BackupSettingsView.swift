import AppKit
import SwiftUI
import FlowCore
import UniformTypeIdentifiers

extension SettingsPage {
    static let backup = SettingsPage(
        id: "backup", title: "Backup & restore", symbol: "externaldrive",
        settings: [
            BackupSettingsView.masterBackup, BackupSettingsView.appDataBackup, BackupSettingsView.engineBackup,
            BackupSettingsView.importBackup, BackupSettingsView.frequency, BackupSettingsView.backupType,
            BackupSettingsView.folder, BackupSettingsView.lastRun,
        ]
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
    static let frequency = SettingInfo("Schedule", keywords: ["automatic", "daily", "weekly", "monthly"])
    static let backupType = SettingInfo("Backup Type", keywords: ["automatic"])
    static let folder = SettingInfo("Backup Folder", keywords: ["automatic"])
    static let lastRun = SettingInfo("Last Backup", keywords: ["automatic", "back up now"])

    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @State private var importer = BackupImporter()
    @State private var choosingFile = false
    @State private var confirmingUndo = false
    @AppStorage("autoBackupFrequency") private var schedule = "NONE"
    @AppStorage("autoBackupType") private var type = BackupKind.appData.rawValue
    @AppStorage("autoBackupFolder") private var folderBookmark: Data?
    @AppStorage("autoBackupLastRun") private var lastBackup = 0.0
    @State private var isBackingUp = false
    @State private var exportError: String?

    var body: some View {
        Form {
            Section {
                exportRow(Self.masterBackup, .master)
                exportRow(Self.appDataBackup, .appData)
                exportRow(Self.engineBackup, .engine)
            } header: {
                Text("Export")
            } footer: {
                Text("Your phone restores these in Flow's settings. It takes past searches, blocked channels and what the recommendations learned from the file, replacing its own. Downloads stay on this Mac, and saved YouTube playlists go without their video lists.")
                    .foregroundStyle(.secondary)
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
            if let undoable = importer.undoable {
                LabeledContent("Last import", value: undoable.info.date.formatted(date: .abbreviated, time: .shortened))
                Button("Undo Last Import…", role: .destructive) { confirmingUndo = true }
                    .disabled(importer.isWorking)
            }
            automaticBackups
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
        .alert("Backup failed", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {} message: {
            Text(exportError ?? "")
        }
        .confirmationDialog("Undo the last import?", isPresented: $confirmingUndo, presenting: importer.undoable) { _ in
            Button("Undo Import", role: .destructive) {
                Task { await importer.undo(library: library, player: playerController) }
            }
        } message: { undoable in
            Text("These go back to how they were before it, losing any changes since: \(undoable.info.parts.map(\.title).formatted()).")
        }
        // While the sheet is open it shows its own errors.
        .alert("Backup", isPresented: errorShown(when: importer.opened == nil)) {} message: {
            Text(importer.errorMessage ?? "")
        }
    }

    private func exportRow(_ info: SettingInfo, _ kind: BackupKind) -> some View {
        LabeledContent {
            Button("Export…") { export(kind) }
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
        let panel = NSSavePanel()
        panel.nameFieldStringValue = kind.fileName(at: .now)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work { try await BackupExporter.data(kind, library: library.data).write(to: url, options: .atomic) }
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
private struct BackupImportSheet: View {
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
                toggle(part, detail: opened.count(part).formatted())
            }
            Picker("Items already on this Mac", selection: $mode) {
                Text("Keep and add to them").tag(BackupMode.add)
                Text("Replace them").tag(BackupMode.replace)
            }
        }
        Section {
            toggle(.recommendations, detail: opened.count(.recommendations) == 0 ? "None" : "")
            toggle(.settings, detail: opened.count(.settings).formatted())
        } header: {
            Text("Always replaced")
        } footer: {
            Text("Recommendations replaces what this Mac has learned (\(library.totalInteractions) videos so far). Settings changes the ones both apps have.")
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
            ForEach(BackupPart.allCases.filter { !$0.isInLibrary && parts.contains($0) }) { part in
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
