import FlowCore
import FlowShared
import SwiftUI

/// Android's icon for a linked device, by the kind it tells.
private func deviceSymbol(_ kind: String) -> String {
    switch kind {
    case "tv": "tv"
    case "tablet": "ipad"
    case "desktop": "laptopcomputer"
    default: "iphone"
    }
}

private func thumbnail(_ videoId: String) -> URL? {
    URL(string: "https://i.ytimg.com/vi/\(videoId)/mqdefault.jpg")
}

private struct SessionArtwork: View {
    let videoId: String
    let height: CGFloat

    var body: some View {
        AsyncImage(url: thumbnail(videoId)) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Color.secondary.opacity(0.2)
        }
        .frame(width: height * 16 / 9, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Opens "Play on" when the group can reach another device. Tinted while the players drive another one.
struct PlayOnButton: View {
    /// The player's look for what opens from its controls, which are always dark.
    let popup: PlayerPopup
    @Environment(PlayOnModel.self) private var playOn
    @State private var isShown = false

    var body: some View {
        if let state = playOn.state, state.available {
            IconButton(state.driving?.place ?? "Play on another device", systemImage: "laptopcomputer.and.iphone") {
                isShown = true
            }
            .foregroundStyle(state.driving == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
            .popover(isPresented: $isShown) { PlayOnPanel().modifier(popup) }
        }
    }
}

/// The "Play on" sheet, as a pop-up: the active session's card, then the group's devices.
struct PlayOnPanel: View {
    @Environment(PlayOnModel.self) private var playOn
    @State private var showsOffline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Play on").font(.title2.weight(.semibold))
                Spacer()
                SettingsButton(page: SettingsPage.linkedDevices.id) { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .tooltip("Manage linked devices")
            }
            if let state = playOn.state {
                if let card = state.card {
                    NowCard(shown: card, busy: state.busy)
                } else {
                    ContentUnavailableView("Nothing is playing on your devices", systemImage: "hifispeaker.2",
                                           description: Text("Start a song or video, then pick where it plays."))
                        .frame(height: 170)
                }
                if let notice = state.notice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                devices(state)
            }
        }
        .padding(16)
        .frame(width: 360)
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .onAppear { playOn.panelShown(true) }
        .onDisappear { playOn.panelShown(false) }
    }

    @ViewBuilder private func devices(_ state: PlayOnState) -> some View {
        Text("Linked devices").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        VStack(spacing: 4) {
            ForEach(state.rows, id: \.did) { row($0, isMoving: state.isMoving) }
            if state.foldOffline {
                Button { showsOffline.toggle() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "icloud.slash").frame(width: 32)
                        VStack(alignment: .leading) {
                            Text("Not available")
                            if !showsOffline {
                                Text(state.offline.map(\.name).joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Image(systemName: showsOffline ? "chevron.up" : "chevron.down")
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                }
            }
            if !state.foldOffline || showsOffline {
                ForEach(state.offline, id: \.did) { row($0, isMoving: state.isMoving) }
            }
        }
    }

    private func row(_ row: PlayOnRow, isMoving: Bool) -> some View {
        Button { playOn.pick(row.did) } label: {
            HStack(spacing: 10) {
                Image(systemName: deviceSymbol(row.kind))
                    .font(.title3)
                    .frame(width: 32, height: 32)
                    .background(row.active ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.quaternary),
                                in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).lineLimit(1)
                    HStack(spacing: 4) {
                        if row.playing, !row.moving, !row.failed {
                            Image(systemName: "waveform").symbolEffect(.variableColor.iterative)
                        }
                        Text(status(row)).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(row.failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                }
                Spacer()
                if row.moving {
                    ProgressView().controlSize(.small)
                } else if row.active {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                }
            }
            .padding(8)
            .background(row.active ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .disabled(isMoving || (row.offline && !row.active))
    }

    private func status(_ row: PlayOnRow) -> String {
        guard row.status.isEmpty else { return row.status }
        guard row.seenAtMs > 0 else { return "Not seen yet" }
        let seen = Foundation.Date(timeIntervalSince1970: Double(row.seenAtMs) / 1000)
        return "Last seen \(seen.formatted(.relative(presentation: .named)))"
    }
}

/// What plays on the active device: where, its picture and title, previous, play and next, and volume.
private struct NowCard: View {
    let shown: PlayOnShown
    let busy: Bool
    @Environment(PlayOnModel.self) private var playOn
    /// The slider's value while it is dragged; otherwise it follows the device.
    @State private var dragged: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(shown.place, systemImage: deviceSymbol(shown.deviceKind))
                .font(.callout.weight(.medium))
                .foregroundStyle(.tint)
                .lineLimit(1)
            HStack(spacing: 12) {
                SessionArtwork(videoId: shown.videoId, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.title).font(.headline).lineLimit(2)
                    if !shown.by.isEmpty {
                        Text(shown.by).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            HStack(spacing: 28) {
                IconButton("Previous", systemImage: "backward.end.fill") { playOn.control("previous") }
                IconButton(shown.playing ? "Pause" : "Play", systemImage: shown.playing ? "pause.fill" : "play.fill") {
                    playOn.control(shown.playing ? "pause" : "play")
                }
                .overlay { if busy { ProgressView().controlSize(.small).allowsHitTesting(false) } }
                IconButton("Next", systemImage: "forward.end.fill") { playOn.control("next") }
            }
            .font(.title2)
            .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.1.fill")
                Slider(value: Binding(get: { dragged ?? Double(shown.volume) }, set: { dragged = $0 }), in: 0...100) { editing in
                    if !editing, let value = dragged {
                        playOn.control("volume", volume: Int(value))
                        dragged = nil
                    }
                }
                .accessibilityLabel("Volume")
                Image(systemName: "speaker.wave.3.fill")
            }
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Android's mini player for another device: the one driven from here, or one playing on its own
/// while this Mac's mini player slot is free.
struct PlayOnBar: View {
    @Environment(PlayOnModel.self) private var playOn
    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var showsPanel = false

    var body: some View {
        VStack {
            Spacer()
            if let driving = playOn.state?.driving {
                bar(driving) {
                    IconButton("Previous", systemImage: "backward.end.fill") { playOn.controlElsewhere("previous") }
                    IconButton(driving.playing ? "Pause" : "Play", systemImage: driving.playing ? "pause.fill" : "play.fill") {
                        playOn.controlElsewhere(driving.playing ? "pause" : "play")
                    }
                    IconButton("Next", systemImage: "forward.end.fill") { playOn.controlElsewhere("next") }
                } action: { showsPanel = true }
                    .popover(isPresented: $showsPanel) { PlayOnPanel() }
            } else if let offered = playOn.state?.offered, !controller.showsMiniPlayer(in: appState) {
                bar(offered) {
                    if !offered.music {
                        Button("Play here") { playOn.playOfferedHere() }
                            .buttonStyle(.glass)
                            .disabled(playOn.state?.busy == true)
                    }
                    IconButton("Close", systemImage: "xmark") { playOn.closeOffered() }
                } action: { playOn.driveOffered() }
                    .help("Control the other device")
            }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private func bar(_ shown: PlayOnShown, @ViewBuilder buttons: () -> some View,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: action) {
                HStack(spacing: 12) {
                    SessionArtwork(videoId: shown.videoId, height: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shown.title).font(.headline).lineLimit(1)
                        Text(playOn.state?.notice ?? shown.place).font(.caption)
                            .foregroundStyle(playOn.state?.notice == nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.red))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            buttons()
        }
        .buttonStyle(.borderless)
        .padding(10)
        .frame(maxWidth: 520)
        // Follows light and dark as the mini player does; the player's glass is made for video.
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }
}

/// Asked the first time a device wants to play here or control playback.
struct PlayOnConsent: ViewModifier {
    let active: Bool
    @Environment(PlayOnModel.self) private var playOn

    func body(content: Content) -> some View {
        let question = playOn.state?.question
        content.alert(question?.title ?? "", isPresented: .constant(active && question != nil)) {
            Button("Allow always") { playOn.answer("always") }
            Button("Allow once") { playOn.answer("once") }
            Button("Decline", role: .cancel) { playOn.answer("decline") }
        } message: {
            Text(question?.body ?? "")
        }
    }
}
