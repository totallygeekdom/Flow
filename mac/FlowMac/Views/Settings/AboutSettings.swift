import SwiftUI
import AppKit
import OSLog
import UniformTypeIdentifiers

extension SettingsPage {
    static let diagnostics = SettingsPage(
        id: "diagnostics", title: "Diagnostics", symbol: "stethoscope",
        settings: [DiagnosticsSettings.resetSession, DiagnosticsSettings.sessionLog, DiagnosticsSettings.crashes]
    ) { DiagnosticsSettings() }

    static let about = SettingsPage(
        id: "about", title: "About", symbol: "info.circle",
        settings: [AboutSettings.version, AboutSettings.license, AboutSettings.notices, AboutSettings.device]
    ) { AboutSettings() }
}

/// What a bug report should say about this Mac and this build.
private enum DeviceInfo {
    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    static var report: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return """
        Flow Mac \(version)
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Model \(String(cString: model))
        """
    }

    static func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }
}

/// Android's "Diagnostics", with what a Mac has for it. Crash reports are kept by macOS itself,
/// and Android's Home snapshots aren't here.
struct DiagnosticsSettings: View {
    static let resetSession = SettingInfo("Reset YouTube session", "A new anonymous visitor, for when videos stop loading")
    static let sessionLog = SettingInfo("Session log", "What Flow has logged since it opened", keywords: ["export", "report"])
    static let crashes = SettingInfo("Crashes", "Crash reports are in the Console app")

    @State private var confirmingReset = false
    @State private var log: LogFile?
    @State private var exporting = false
    @State private var status: String?

    var body: some View {
        Form {
            LabeledContent {
                Button("Reset…") { confirmingReset = true }
            } label: {
                SettingLabel(Self.resetSession)
            }
            .id(Self.resetSession.title)
            LabeledContent {
                Button("Export…", action: export)
            } label: {
                SettingLabel(Self.sessionLog)
            }
            .id(Self.sessionLog.title)
            if let status { Text(status).foregroundStyle(.secondary) }
            LabeledContent {
                Button("Open Console") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Console.app"))
                }
            } label: {
                SettingLabel(Self.crashes)
            }
            .id(Self.crashes.title)
        }
        .confirmationDialog("Reset YouTube session?", isPresented: $confirmingReset) {
            Button("Reset") { SharedEngine.resetSession() }
        }
        .fileExporter(isPresented: $exporting, document: log, contentType: .plainText,
                      defaultFilename: "flow_log") { result in
            if case .failure(let error) = result { status = error.localizedDescription }
        }
    }

    private func export() {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let lines = try store.getEntries()
                .compactMap { $0 as? OSLogEntryLog }
                .map { "\($0.date.formatted(.iso8601)) \($0.category): \($0.composedMessage)" }
            log = LogFile(text: DeviceInfo.report + "\n\n" + lines.joined(separator: "\n"))
            exporting = true
        } catch {
            status = error.localizedDescription
        }
    }
}

private struct LogFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// Android's "About Flow". Its donations page isn't here.
struct AboutSettings: View {
    static let version = SettingInfo("Version")
    static let license = SettingInfo("License", "GNU GPL v3", keywords: ["gpl"])
    static let notices = SettingInfo("Open source notices", "Word lists and code from other projects")
    static let device = SettingInfo("Device Info", keywords: ["model", "macos"])

    @State private var showsNotices = false

    var body: some View {
        Form {
            // What macOS's own About window showed, which this page stands in for.
            Section("App") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Flow")
                        .font(.title2.weight(.semibold))
                }
                LabeledContent(Self.version.title, value: DeviceInfo.version).id(Self.version.title)
                LabeledContent("Creator") { Link("A-EDev", destination: URL(string: "https://github.com/A-EDev")!) }
            }
            Section("Contact") {
                Link("Website (flow-tube.org)", destination: URL(string: "https://flow-tube.org")!)
                Link("Reddit (r/Flow_Official)", destination: URL(string: "https://www.reddit.com/r/Flow_Official/")!)
                Link("GitHub", destination: URL(string: "https://github.com/Flow-Tube/Flow")!)
                Link("Changelog", destination: URL(string: "https://github.com/Flow-Tube/Flow/releases")!)
            }
            Section("Legal") {
                Link("License: GNU GPL v3", destination: URL(string: "https://github.com/Flow-Tube/Flow/blob/main/License")!)
                    .id(Self.license.title)
                Link("NewPipe Extractor", destination: URL(string: "https://github.com/TeamNewPipe/NewPipeExtractor")!)
                Button(Self.notices.title) { showsNotices = true }.id(Self.notices.title)
            }
            Section(Self.device.title) {
                Text(DeviceInfo.report).textSelection(.enabled)
                Button("Copy", action: DeviceInfo.copy)
            }
            .id(Self.device.title)
        }
        .sheet(isPresented: $showsNotices) { NoticesSheet() }
    }
}

private struct NoticesSheet: View {
    @Environment(\.dismiss) private var dismiss

    private var notices: String {
        Bundle.main.url(forResource: "notices", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "The notices file is missing from this build."
    }

    var body: some View {
        VStack(alignment: .trailing) {
            ScrollView {
                Text(notices).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding()
        .frame(width: 520, height: 440)
    }
}
