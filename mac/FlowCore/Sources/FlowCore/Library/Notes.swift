import Foundation

/// What a note is about, saved with it so the Notes page can show it later.
public struct NoteInfo: Codable, Sendable, Equatable {
    public var updatedAt: Date
    public var title: String?
    public var channelName: String?
    public var channelId: String?
    public var thumbnailURL: URL?
    public var duration: TimeInterval?
    public var subscriberText: String?
    /// Where you dragged it in the custom order.
    public var position: Int?
}

/// One note on a video or a channel.
public struct Note: Identifiable, Sendable, Equatable {
    public enum Kind: String, Sendable { case video, channel }

    public var kind: Kind
    public var targetId: String
    public var text: String
    public var info: NoteInfo

    public var id: String { Self.key(kind, targetId) }

    static func key(_ kind: Kind, _ targetId: String) -> String { "\(kind.rawValue):\(targetId)" }

    public var link: String {
        kind == .video ? "https://www.youtube.com/watch?v=\(targetId)" : "https://www.youtube.com/channel/\(targetId)"
    }

    /// Android's share text: each note's title and link, then the note itself.
    public static func shareText(_ notes: [Note]) -> String {
        notes.map { [$0.info.title, $0.link, $0.text].compactMap { $0 }.joined(separator: "\n") }
            .joined(separator: "\n\n")
    }
}

extension LibraryData {
    /// Every note, newest edit first. Notes saved before their details were kept are filled in
    /// from what else the library knows.
    public var notes: [Note] {
        let videos = Dictionary(
            (history.map(\.video) + liked + watchLater + userPlaylists.flatMap(\.videos)).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        let channels = Dictionary(subscriptions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let onVideos = videoNotes.map { id, text in
            Note(kind: .video, targetId: id, text: text,
                 info: noteInfo[Note.key(.video, id)] ?? Self.info(for: videos[id], at: .distantPast))
        }
        let onChannels = channelNotes.map { id, text in
            Note(kind: .channel, targetId: id, text: text,
                 info: noteInfo[Note.key(.channel, id)] ?? Self.info(for: channels[id], at: .distantPast))
        }
        return (onVideos + onChannels).sorted { ($0.info.updatedAt, $1.id) > ($1.info.updatedAt, $0.id) }
    }

    private static func info(for video: Video?, at date: Date) -> NoteInfo {
        NoteInfo(updatedAt: date, title: video?.title, channelName: video?.channelName,
                 channelId: video?.channelId, thumbnailURL: video?.thumbnailURL, duration: video?.duration)
    }

    private static func info(for channel: Channel?, at date: Date) -> NoteInfo {
        NoteInfo(updatedAt: date, title: channel?.name, channelName: channel?.name, channelId: channel?.id,
                 thumbnailURL: channel?.thumbnailURL, subscriberText: channel?.subscriberText)
    }

    /// Saves a video's note with what the Notes page shows about it. An empty note is removed.
    public mutating func setNote(_ text: String, on video: Video, at date: Date = .now) {
        setNote(text, videoId: video.id)
        stamp(Note.key(.video, video.id), kept: videoNotes[video.id] != nil, Self.info(for: video, at: date))
    }

    public mutating func setNote(_ text: String, on channel: Channel, at date: Date = .now) {
        setChannelNote(text, channelId: channel.id)
        stamp(Note.key(.channel, channel.id), kept: channelNotes[channel.id] != nil, Self.info(for: channel, at: date))
    }

    private mutating func stamp(_ key: String, kept: Bool, _ info: NoteInfo) {
        var info = info
        info.position = noteInfo[key]?.position
        noteInfo[key] = kept ? info : nil
    }

    /// New words for a note that already exists.
    public mutating func editNote(_ note: Note, to text: String, at date: Date = .now) {
        var edited = note
        edited.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.info.updatedAt = date
        if edited.text.isEmpty { deleteNotes([note]) } else { restoreNotes([edited]) }
    }

    public mutating func deleteNotes(_ notes: [Note]) {
        for note in notes {
            if note.kind == .video { videoNotes[note.targetId] = nil } else { channelNotes[note.targetId] = nil }
            noteInfo[note.id] = nil
        }
    }

    public mutating func restoreNotes(_ notes: [Note]) {
        for note in notes {
            if note.kind == .video { videoNotes[note.targetId] = note.text } else { channelNotes[note.targetId] = note.text }
            noteInfo[note.id] = note.info
        }
    }

    /// Keeps `ordered` in this order when sorting by Custom order.
    public mutating func orderNotes(_ ordered: [Note]) {
        for (index, note) in ordered.enumerated() {
            var info = note.info
            info.position = index
            noteInfo[note.id] = info
        }
    }
}
