import SwiftUI
import FlowCore

/// A panel of the video page. Android opens these as sheets, or beside the video on a tablet;
/// here one at a time takes the top of the right column, as YouTube shows a playlist. With no
/// side column (full screen, or a narrow window) the player's buttons open popovers instead.
enum VideoPanel: Equatable {
    /// The queue isn't a panel of its own state: it's what the column shows when nothing else is open.
    case queue
    case chapters
    case transcript
    case liveChat
    case save
    case collaborators
    case download
    case sleepTimer
    case settings(PlayerSettingsPage)
}

enum PlayerSettingsPage: Equatable {
    case main, quality, speed, captions
}

/// The heading every side panel shares: its title, and the button that closes it.
struct PanelHeader: View {
    let title: String
    var subtitle: String?
    /// Set on a page inside a panel, to go back to the panel's first page.
    var onBack: (() -> Void)?
    /// A panel's own menu, beside the close button.
    var accessory: AnyView?
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                IconButton("Back", systemImage: "chevron.left", action: onBack)
                    .buttonStyle(.borderless)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            accessory
            IconButton("Close", systemImage: "xmark", action: onClose)
                .buttonStyle(.borderless)
        }
        .padding(12)
    }
}

/// A full-width row of a side panel: a name, then the current value or a tick.
private struct PanelRow: View {
    let title: String
    var value: String?
    var isChosen = false
    var opensPage = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
                if opensPage { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// Android's "Save to" sheet: Watch Later, your playlists, and a new one.
struct SavePanel: View {
    let video: Video
    var onClose: () -> Void
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Save to", onClose: onClose)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    PanelRow(title: "Watch Later", isChosen: library.isInWatchLater(video)) {
                        library.toggleWatchLater(video)
                    }
                    ForEach(library.data.userPlaylists) { playlist in
                        PanelRow(title: playlist.name, isChosen: playlist.contains(video.id)) {
                            library.togglePlaylistMembership(video, in: playlist.id)
                        }
                    }
                    Divider()
                    PanelRow(title: "New Playlist…") { library.nameRequest = PlaylistNameRequest(adding: video) }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct SleepTimerSidePanel: View {
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Sleep Timer", onClose: onClose)
            Divider()
            ScrollView { SleepTimerPanel(inSidePanel: true) }
        }
    }
}

/// Android's player settings sheet: quality, speed, captions and picture in picture.
struct PlayerSettingsPanel: View {
    let page: PlayerSettingsPage
    var open: (PlayerSettingsPage) -> Void
    var onClose: () -> Void
    @Environment(PlayerController.self) private var controller
    @AppStorage("speedSliderEnabled") private var speedSlider = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: title, onBack: page == .main ? nil : { open(.main) }, onClose: onClose)
            Divider()
            ScrollView {
                VStack(spacing: 0) { rows }
                    .padding(.vertical, 4)
            }
        }
    }

    private var title: String {
        switch page {
        case .main: "Player Settings"
        case .quality: "Quality"
        case .speed: "Playback Speed"
        case .captions: "Captions"
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch page {
        case .main:
            PanelRow(title: "Quality", value: "\(controller.maxHeight)p", opensPage: true) { open(.quality) }
            PanelRow(title: "Playback Speed", value: rateLabel(controller.rate), opensPage: true) { open(.speed) }
            if !controller.captionTracks.isEmpty {
                PanelRow(title: "Captions", value: controller.selectedCaption?.name ?? "Off", opensPage: true) {
                    open(.captions)
                }
            }
            PanelRow(title: controller.isPictureInPictureActive ? "Exit Picture in Picture" : "Picture in Picture") {
                controller.togglePictureInPicture()
            }
        case .quality:
            ForEach(PlayerController.qualityOptions, id: \.self) { height in
                PanelRow(title: "\(height)p", isChosen: controller.maxHeight == height) { controller.maxHeight = height }
            }
        case .speed:
            if speedSlider {
                SpeedSliderPanel(inSidePanel: true)
            } else {
                ForEach(PlayerController.rateOptions, id: \.self) { rate in
                    PanelRow(title: rateLabel(rate), isChosen: controller.rate == rate) { controller.chooseSpeed(rate) }
                }
            }
        case .captions:
            PanelRow(title: "Off", isChosen: controller.selectedCaption == nil) {
                Task { await controller.selectCaption(nil) }
            }
            ForEach(controller.captionTracks) { track in
                PanelRow(title: track.isAutomatic && !track.isTranslated ? "\(track.name) (auto)" : track.name,
                         isChosen: controller.selectedCaption == track) {
                    Task { await controller.selectCaption(track) }
                }
            }
            Divider()
            SettingsLink { Text("Subtitle Style…") }
                .padding(12)
        }
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "Normal" : "\(rate.formatted())×"
    }
}
