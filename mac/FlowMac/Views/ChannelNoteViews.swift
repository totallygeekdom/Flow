import SwiftUI
import FlowCore

/// Android's "Note about this channel": private text you keep on a channel.
struct ChannelNoteSheet: View {
    let channel: Channel

    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryModel.self) private var library
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Note about this channel").font(.title3.bold())
            Text(channel.name).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(width: 420, height: 180)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Write a note for yourself…")
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                if library.data.channelNotes[channel.id] != nil {
                    Button("Delete", role: .destructive) {
                        library.setChannelNote("", on: channel)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    library.setChannelNote(text, on: channel)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .onAppear { text = library.data.channelNotes[channel.id] ?? "" }
    }
}

/// The note on a channel's page, or the button that starts one.
struct ChannelNoteCard: View {
    let channel: Channel

    @Environment(LibraryModel.self) private var library
    @AppStorage("channelNotesEnabled") private var channelNotesSetting = true
    @AppStorage("notesEnabled") private var personalNotes = true
    private var isEnabled: Bool { personalNotes && channelNotesSetting }
    @State private var isEditing = false

    var body: some View {
        if isEnabled {
            Group {
                if let note = library.data.channelNotes[channel.id] {
                    Button { isEditing = true } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "note.text")
                            Text(note)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    .help("Edit note")
                } else {
                    Button { isEditing = true } label: {
                        Label("Add note", systemImage: "note.text.badge.plus")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .sheet(isPresented: $isEditing) { ChannelNoteSheet(channel: channel) }
        }
    }
}
