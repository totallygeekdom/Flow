import SwiftUI
import FlowCore

/// Home when it has nothing to show and can't load. Like Android, the newest downloads follow
/// the error, so there is still something to play offline.
struct HomeOfflineView: View {
    let message: String
    var retry: () -> Void
    @Environment(DownloadManager.self) private var downloads
    @Environment(AppState.self) private var appState

    var body: some View {
        let saved = downloads.items
            .filter { downloads.isDownloaded($0.id) }
            .sorted { $0.date > $1.date }
            .prefix(6)
        if saved.isEmpty {
            error
        } else {
            List {
                error.frame(minHeight: 220)
                Section {
                    ForEach(Array(saved)) { item in
                        Button { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) } label: {
                            VStack(alignment: .leading) {
                                Text(item.title).lineLimit(2)
                                Text(item.channelName).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .clickable()
                    }
                } header: {
                    Button { appState.selectedSection = .library } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Downloads").font(.headline)
                                Text("Saved on this Mac, ready to play").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverHelp("Open Library")
                }
            }
        }
    }

    private var error: some View {
        ContentUnavailableView {
            Label("Couldn't Load Home", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Retry", action: retry).emptyStateButton()
        }
    }
}
