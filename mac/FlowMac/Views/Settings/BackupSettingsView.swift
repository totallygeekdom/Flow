import AppKit
import SwiftUI
import FlowCore

extension SettingsPage {
    static let backup = SettingsPage(
        id: "backup", title: "Backup & restore", symbol: "externaldrive",
        settings: [BackupSettingsView.importBackup]
    ) { BackupSettingsView() }
}

/// Settings > Backup & restore: bring in a backup from Flow on Android, or undo the last one.
struct BackupSettingsView: View {
    static let importBackup = SettingInfo("Import from Android", keywords: ["master backup", "restore", "undo"])

    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var playerController
    @State private var importer = BackupImporter()
    @State private var confirmingUndo = false
    @State private var isDropTarget = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Choose Backup…") { chooseBackup() }
                        .help("Choose the backup zip, or the folder it unpacked to")
                        .disabled(importer.isWorking)
                } label: {
                    SettingLabel(Self.importBackup)
                }
                        .disabled(importer.isWorking)
                } label: {
                    SettingLabel(Self.importBackup)
                }
                .id(Self.importBackup.title)
            } footer: {
                Text("On your phone, make a master backup in Flow's settings and copy it to this Mac. Choose the zip or its unpacked folder, or drop either here. You choose what to import before anything changes.")
                    .foregroundStyle(.secondary)
            }
            if let undoable = importer.undoable {
                LabeledContent("Last import", value: undoable.info.date.formatted(date: .abbreviated, time: .shortened))
                Button("Undo Last Import…", role: .destructive) { confirmingUndo = true }
                    .disabled(importer.isWorking)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !importer.isWorking, importer.opened == nil, let url = urls.first else { return false }
            Task { await importer.open(url) }
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3).padding(4)
            }
        }
        .sheet(item: $importer.opened) { opened in
            BackupImportSheet(importer: importer, opened: opened)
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

    /// Shows the Open window. It's AppKit's own, rather than `.fileImporter`, so that it can start
    /// in Downloads and show every file: what's inside decides whether something is a backup.
    private func chooseBackup() {
        let panel = NSOpenPanel()
        panel.message = "Choose the flow_master_backup zip, or the folder it unpacked to."
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        // A sandboxed app's idea of "home" is its own container, so ask the system for yours.
        if let home = getpwuid(getuid())?.pointee.pw_dir {
            panel.directoryURL = URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Downloads")
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await importer.open(url) }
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
