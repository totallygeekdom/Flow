import SwiftUI
import UniformTypeIdentifiers
import FlowCore

/// Android's transcript sheet: the captions as a list that follows the video. Click a line to
/// go there. Scrolling the list stops the following until you press "Sync to video".
struct TranscriptPanel: View {
    let video: Video
    var onClose: () -> Void

    @Environment(PlayerController.self) private var controller
    /// Android's "transcript language" and subtitle language, "none" when never picked.
    @AppStorage("transcriptLanguage") private var rememberedLanguage = "none"
    @AppStorage("preferredSubtitleLanguage") private var subtitleLanguage = "none"

    @State private var picked: CaptionTrack?
    @State private var transcript = Transcript.empty
    @State private var rows: [TranscriptRow] = []
    @State private var isLoading = true
    @State private var query = ""
    @State private var following = true
    @State private var isHovering = false
    @State private var scrollMonitor: Any?

    private var track: CaptionTrack? {
        Transcript.track(controller.captionTracks, picked: picked, showing: controller.selectedCaption,
                         remembered: rememberedLanguage, subtitleLanguage: subtitleLanguage)
    }

    private var activeStart: Int64? {
        transcript.activeStart(at: Int64(controller.currentTime * 1000))
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Transcript", accessory: transcript.isEmpty ? nil : AnyView(exportMenu),
                        onClose: onClose)
            if !transcript.isEmpty || controller.captionTracks.count > 1 {
                searchAndLanguage
            }
            Divider()
            content
        }
        .task(id: track) { await load(track) }
        .onChange(of: query) { updateRows() }
        .onChange(of: controller.chapters.count) { updateRows() }
        .onAppear {
            // Only the reader's own scrolling stops the following.
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                if isHovering, event.scrollingDeltaY != 0 { following = false }
                return event
            }
        }
        .onDisappear {
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
            scrollMonitor = nil
        }
    }

    private var searchAndLanguage: some View {
        HStack(spacing: 8) {
            if !transcript.isEmpty {
                TextField("Search transcript", text: $query)
                    .textFieldStyle(.roundedBorder)
            }
            if controller.captionTracks.count > 1 {
                Menu {
                    ForEach(controller.captionTracks) { option in
                        Toggle(name(option), isOn: Binding(get: { option == track }, set: { _ in choose(option) }))
                    }
                } label: {
                    Text(track.map(name) ?? "Language").lineLimit(1)
                }
                .frame(maxWidth: 150)
                .help("Transcript language")
                .clickable()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if rows.isEmpty {
            Text(transcript.isEmpty ? "No transcript for this video" : "No lines match")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    private var list: some View {
        let active = activeStart
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        if row.isHeading {
                            Text(row.text)
                                .font(.subheadline.bold())
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                                .padding(.bottom, 4)
                        } else {
                            line(row, isActive: row.startMs == active)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .onHover { isHovering = $0 }
            .onAppear { follow(proxy) }
            .onChange(of: active) { follow(proxy) }
            .onChange(of: following) { follow(proxy) }
            .overlay(alignment: .bottom) {
                if !following, query.isEmpty, active != nil {
                    Button("Sync to video", systemImage: "arrow.down.to.line") { following = true }
                        .buttonStyle(.borderedProminent)
                        .clickable()
                        .help("Follow the video again")
                        .padding(8)
                }
            }
        }
    }

    private func line(_ row: TranscriptRow, isActive: Bool) -> some View {
        Button {
            controller.seek(to: Double(row.startMs) / 1000)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Video.format(seconds: Double(row.startMs) / 1000) ?? "0:00")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tint)
                    .frame(minWidth: 40, alignment: .leading)
                Text(row.text)
                    .fontWeight(isActive ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isActive ? Color.accentColor.opacity(0.15) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .contextMenu {
            Button("Copy Line") { copy(row.text) }
        }
    }

    private var exportMenu: some View {
        Menu {
            Button("Copy Transcript") { copy(transcript.text(chapters: controller.chapters, withTimestamps: false)) }
            Button("Copy with Timestamps") { copy(transcript.text(chapters: controller.chapters, withTimestamps: true)) }
            Button("Save as Text File…") { save() }
        } label: {
            Label("Transcript actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Copy or save the transcript")
        .clickable()
    }

    private func name(_ track: CaptionTrack) -> String {
        track.isAutomatic && !track.isTranslated ? "\(track.name) (auto)" : track.name
    }

    private func choose(_ option: CaptionTrack) {
        picked = option
        if let language = Transcript.languageToRemember(controller.captionTracks, picked: option) {
            rememberedLanguage = language
        }
    }

    private func load(_ track: CaptionTrack?) async {
        transcript = .empty
        rows = []
        following = true
        isLoading = track != nil
        guard let track else { return }
        let data = try? await URLSession.shared.data(from: track.jsonURL).0
        guard !Task.isCancelled else { return }
        transcript = Transcript.parse(data.flatMap { String(data: $0, encoding: .utf8) } ?? "")
        isLoading = false
        updateRows()
    }

    private func updateRows() {
        rows = transcript.rows(chapters: controller.chapters, query: query)
    }

    /// Keeps the spoken line a quarter of the way down.
    private func follow(_ proxy: ScrollViewProxy) {
        guard following, query.isEmpty, let start = activeStart else { return }
        withAnimation { proxy.scrollTo("l\(start)", anchor: UnitPoint(x: 0.5, y: 0.25)) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let title = [video.title, track?.name].compactMap { $0 }.joined(separator: " - ")
        panel.nameFieldStringValue = title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: " ") + ".txt"
        let text = transcript.text(chapters: controller.chapters, withTimestamps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
