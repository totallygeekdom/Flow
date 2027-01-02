import Foundation
import SQLite3

/// Reads NewPipe's database, `newpipe.db`, with the same queries Android's imports use.
/// It gives back the rows as they are; making videos of them is the app's job.
public struct NewPipeDatabase {
    public struct Watch: Sendable, Equatable {
        public var url: String
        public var title: String
        public var durationSeconds: Int
        public var uploader: String
        public var uploaderURL: String
        public var thumbnailURL: String
        /// Milliseconds since 1970 as a number, or a date written out. Nil when NewPipe has neither.
        public var accessed: Accessed?
        public var positionMs: Int
    }

    public enum Accessed: Sendable, Equatable {
        case milliseconds(Int)
        case text(String)
    }

    public struct List: Sendable, Equatable {
        public var id: Int
        public var name: String
        /// The videos' links, in order.
        public var urls: [String]
    }

    public struct DatabaseError: LocalizedError {
        public init() {}
        public var errorDescription: String? { "That isn't a NewPipe database." }
    }

    /// Where the database sits in a NewPipe backup zip.
    public static func isDatabaseEntry(_ name: String) -> Bool { name == "newpipe.db" || name.hasSuffix("/newpipe.db") }

    private let file: URL

    /// `file` should be a copy Flow may write to: SQLite needs that for some databases.
    public init(file: URL) { self.file = file }

    public func watches() throws -> [Watch] {
        try read("""
            SELECT s.url, s.title, s.duration, s.uploader, s.uploader_url, s.thumbnail_url,
                   h.access_date, COALESCE(ss.progress_time, 0)
            FROM stream_history h
            INNER JOIN streams s ON s.uid = h.stream_id
            LEFT JOIN stream_state ss ON ss.stream_id = s.uid
            ORDER BY h.access_date DESC
            """) { row in
            let accessed: Accessed? = switch sqlite3_column_type(row, 6) {
            case SQLITE_INTEGER: .milliseconds(number(row, 6))
            case SQLITE_TEXT: .text(text(row, 6))
            default: nil
            }
            return Watch(
                url: text(row, 0), title: text(row, 1), durationSeconds: number(row, 2), uploader: text(row, 3),
                uploaderURL: text(row, 4), thumbnailURL: text(row, 5), accessed: accessed, positionMs: number(row, 7))
        }
    }

    public func playlists() throws -> [List] {
        let urls = try read("SELECT uid, url FROM streams") { (number($0, 0), text($0, 1)) }
        let byId = Dictionary(urls, uniquingKeysWith: { first, _ in first })
        var videos: [Int: [String]] = [:]
        let joins = try read("SELECT playlist_id, stream_id FROM playlist_stream_join ORDER BY join_index ASC") {
            (number($0, 0), number($0, 1))
        }
        for (list, stream) in joins {
            if let url = byId[stream] { videos[list, default: []].append(url) }
        }
        return try read("SELECT uid, name FROM playlists") { row in
            List(id: number(row, 0), name: text(row, 1), urls: videos[number(row, 0)] ?? [])
        }
    }

    private func read<Row>(_ query: String, _ row: (OpaquePointer) -> Row) throws -> [Row] {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { throw DatabaseError() }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw DatabaseError()
        }
        var rows: [Row] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(row(statement))
            case SQLITE_DONE: return rows
            default: throw DatabaseError()
            }
        }
    }

    private func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    private func number(_ row: OpaquePointer, _ column: Int32) -> Int { Int(sqlite3_column_int64(row, column)) }
}
