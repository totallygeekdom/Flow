import UniformTypeIdentifiers

/// The other apps you can bring data from, as Android groups its imports. Music is left out for now.
enum AppImportSource: String, CaseIterable, Identifiable {
    case youTube = "YouTube", newPipe = "NewPipe", libreTube = "LibreTube", freeTube = "FreeTube"

    var id: String { rawValue }
    var kinds: [AppImportKind] { AppImportKind.allCases.filter { $0.source == self } }
}

/// Android's `ImportKind`, for other apps, with its titles and descriptions.
enum AppImportKind: CaseIterable, Identifiable {
    case takeout, youTubeSubscriptions, youTubeHistory, youTubeLikes, youTubePlaylist, watchLater
    case newPipeSubscriptions, newPipeHistory, newPipePlaylists
    case libreTubeSubscriptions, libreTubeHistory, libreTubePlaylists
    case freeTubeHistory

    var id: Self { self }

    var source: AppImportSource {
        switch self {
        case .takeout, .youTubeSubscriptions, .youTubeHistory, .youTubeLikes, .youTubePlaylist, .watchLater: .youTube
        case .newPipeSubscriptions, .newPipeHistory, .newPipePlaylists: .newPipe
        case .libreTubeSubscriptions, .libreTubeHistory, .libreTubePlaylists: .libreTube
        case .freeTubeHistory: .freeTube
        }
    }

    var info: SettingInfo {
        let (title, text): (String, String) = switch self {
        case .takeout:
            ("Import from Google Takeout",
             "Subscriptions, history, searches, playlists and likes from Google Takeout. Pick every ZIP of the export.")
        case .youTubeSubscriptions: ("Import from YouTube", "Import subscriptions from YouTube Takeout (CSV).")
        case .youTubeHistory:
            ("Import Watch History", "Import your watch history from YouTube Takeout (watch-history.html).")
        case .youTubeLikes: ("Import Likes", "Import liked videos from a Google Takeout My Activity export (JSON).")
        case .youTubePlaylist:
            ("Import YouTube Playlist", "Import a playlist from YouTube Takeout CSV (Playlist-<name>.csv).")
        case .watchLater:
            ("Import Watch Later",
             "Import a YouTube Takeout CSV straight into your Watch Later list, whatever the file is named.")
        case .newPipeSubscriptions: ("Import from NewPipe", "Import subscriptions from a NewPipe export file (JSON).")
        case .newPipeHistory:
            ("Import NewPipe History", "Import your watch history from a NewPipe backup ZIP or newpipe.db file.")
        case .newPipePlaylists: ("Import NewPipe Playlists", "Import your NewPipe local playlists from a backup ZIP file.")
        case .libreTubeSubscriptions:
            ("Import from LibreTube", "Import subscriptions from a LibreTube backup file (JSON).")
        case .libreTubeHistory:
            ("Import LibreTube watch history", "Videos and how far you got, from a LibreTube backup file (JSON).")
        case .libreTubePlaylists:
            ("Import LibreTube Playlists", "Import your LibreTube local playlists from a backup JSON file.")
        case .freeTubeHistory: ("Import FreeTube History", "Import your watch history from a FreeTube export JSON file.")
        }
        return SettingInfo(title, text, keywords: ["import", source.rawValue])
    }

    /// What the open panel offers. Empty means any file.
    var fileTypes: [UTType] {
        switch self {
        case .takeout, .newPipePlaylists: [.zip]
        case .youTubeSubscriptions, .youTubePlaylist, .watchLater: [.commaSeparatedText, .plainText]
        case .youTubeLikes: [.json, .zip]
        case .newPipeSubscriptions, .libreTubeSubscriptions, .libreTubeHistory, .libreTubePlaylists: [.json]
        // FreeTube names its export .db, and Takeout's history can be .html or .json.
        case .youTubeHistory, .newPipeHistory, .freeTubeHistory: []
        }
    }

    var takesSeveralFiles: Bool { self == .takeout }
}
