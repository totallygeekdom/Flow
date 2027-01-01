import SwiftUI
import FlowCore

/// Android's "Submit segment" dialog: marks a stretch of this video for everyone who uses
/// SponsorBlock. The end starts at the current position.
struct SponsorSubmitView: View {
    var onDone: () -> Void

    @Environment(PlayerController.self) private var controller
    @State private var start = ""
    @State private var end = ""
    @State private var category = "sponsor"
    @State private var message: String?
    @State private var startInvalid = false
    @State private var endInvalid = false
    @State private var isSending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Submit Segment").font(.headline)
            HStack(spacing: 8) {
                field("Start", text: $start, invalid: startInvalid)
                IconButton("Swap start and end", systemImage: "arrow.left.arrow.right") { (start, end) = (end, start) }
                field("End", text: $end, invalid: endInvalid)
            }
            Picker("Category", selection: $category) {
                ForEach(controller.submittableSponsorCategories, id: \.self) { Text(SponsorCategory.title($0)).tag($0) }
            }
            Text("Sent to sponsor.ajay.app, where everyone can see it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let message { Text(message).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onDone)
                    .keyboardShortcut(.cancelAction)
                Button("Create") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSending)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { end = Video.format(seconds: controller.currentTime) ?? "0:00" }
    }

    private func field(_ label: String, text: Binding<String>, invalid: Bool) -> some View {
        TextField(label, text: text, prompt: Text(label))
            .textFieldStyle(.roundedBorder)
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(.red, lineWidth: invalid ? 1 : 0) }
    }

    /// "1:02:03", "4:05" or plain seconds.
    private static func seconds(_ text: String) -> Double? {
        let fields = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var total = 0.0
        for field in fields {
            guard let value = Double(field.trimmingCharacters(in: .whitespaces)) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    private func submit() {
        let from = Self.seconds(start)
        let to = Self.seconds(end)
        startInvalid = from == nil
        endInvalid = from != nil && (to == nil || to! <= from!)
        guard let from, let to, to > from else { return }
        isSending = true
        message = nil
        Task {
            if await controller.submitSponsorSegment(start: from, end: to, category: category) {
                onDone()
            } else {
                message = "The segment wasn't accepted."
                isSending = false
            }
        }
    }
}
