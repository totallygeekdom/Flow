import FlowCore
import FlowShared

/// A time written in a note, read by Android's `NoteMoments`.
struct NoteTime: Identifiable {
    let seconds: Double
    let label: String
    var id: Double { seconds }

    static func all(in note: Note) -> [NoteTime] {
        guard note.kind == .video else { return [] }
        let duration = Int64((note.info.duration ?? 0) * 1000)
        return NoteMoments.shared.timeline(text: note.text, durationMs: duration)
            .map { NoteTime(seconds: Double($0.positionMs) / 1000, label: $0.label) }
    }
}
