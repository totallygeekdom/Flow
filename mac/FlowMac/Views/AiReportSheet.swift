import FlowCore
import SwiftUI

/// Android's "Report AI channel": names the channel and waits for you before anything is sent.
struct AiReportSheet: View {
    let video: Video

    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("aiListReportName") private var submitter = ""
    @State private var check: SharedAiReport.Check?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Report AI channel").font(.title3.bold())
            switch check {
            case nil:
                Text("Looking up the channel…")
                ProgressView().controlSize(.small)
            case .ready(let handle):
                Text("Report \(handle) to AiSList, with this video as evidence?")
                Text("Reviewers check every report before a channel is added.").foregroundStyle(.secondary)
            case .listed(let verdict):
                Text(verdict == "BLOCK" ? "This channel is already on the AiSList block list"
                     : "This channel is already on the AiSList warn list")
            case .noName: Text("Set a submitter name in Settings, Integrations first")
            case .noHandle: Text("Can't find this channel's handle")
            case .lookupFailed: Text("Couldn't look up this channel, try again later")
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if case .ready(let handle) = check {
                    Button("Report") { send(handle) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 400, alignment: .leading)
        .task {
            if submitter.trimmingCharacters(in: .whitespaces).isEmpty {
                check = .noName
            } else {
                check = await SharedAiReport.check(channelId: video.channelId ?? "")
            }
        }
    }

    /// Sends after the sheet closes; the message says how AiSList answered.
    private func send(_ handle: String) {
        let library = library
        let (videoId, name) = (video.id, submitter)
        Task {
            let answer = await SharedAiReport.submit(handle: handle, videoId: videoId, name: name)
            library.announce(answer)
        }
        dismiss()
    }
}
