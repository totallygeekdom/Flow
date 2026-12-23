import SwiftUI
import FlowCore

/// Android's "Action buttons" sheet: choose and order the buttons under a video.
struct ActionButtonsSettings: View {
    @AppStorage("watchActionOrder") private var order = ""
    @AppStorage("hiddenWatchActions") private var hidden = ""
    @AppStorage("combineShareActions") private var combineShare = true
    @AppStorage("watchActionsIconOnly") private var iconOnly = false
    @AppStorage("videoNotesEnabled") private var notesEnabled = true
    @AppStorage("videoCardActionsEnabled") private var cardActions = false
    @AppStorage("videoCardMarkWatchedEnabled") private var cardMarkWatched = false

    var body: some View {
        List {
            Section("Video cards") {
                Toggle(isOn: $cardActions) {
                    Text("Video card like & dislike buttons")
                    Text("Like and dislike buttons on cards to tune your feed")
                }
                Toggle("Mark as watched button on cards", isOn: $cardMarkWatched)
                Toggle("Video notes", isOn: $notesEnabled)
            }
            Section("Under a video") {
                Toggle(isOn: $combineShare) {
                    Text("One Share button")
                    Text("Share also copies the link")
                }
                Toggle("Icon-only buttons", isOn: $iconOnly)
                Text("Drag to reorder.").font(.caption).foregroundStyle(.secondary)
                ForEach(WatchAction.ordered(order)) { action in
                    Toggle(isOn: visibility(action)) { Label(title(action), systemImage: symbol(action)) }
                }
                .onMove { from, to in
                    var actions = WatchAction.ordered(order)
                    actions.move(fromOffsets: from, toOffset: to)
                    order = WatchAction.serialize(actions)
                }
                Button("Reset") {
                    order = ""
                    hidden = ""
                }
                .disabled(order.isEmpty && hidden.isEmpty)
            }
        }
        .frame(height: 460)
    }

    private func visibility(_ action: WatchAction) -> Binding<Bool> {
        Binding(
            get: { !hidden.split(separator: ",").contains(Substring(action.rawValue)) },
            set: { visible in
                var names = hidden.split(separator: ",").map(String.init).filter { $0 != action.rawValue }
                if !visible { names.append(action.rawValue) }
                hidden = names.joined(separator: ",")
            }
        )
    }

    private func title(_ action: WatchAction) -> String {
        switch action {
        case .likeDislike: "Like and dislike"
        case .save: "Save"
        case .download: "Download"
        case .watched: "Mark watched"
        case .share: "Share"
        case .copyLink: "Copy link"
        case .copyAtTime: "Copy at time"
        case .note: "Note"
        }
    }

    private func symbol(_ action: WatchAction) -> String {
        switch action {
        case .likeDislike: "hand.thumbsup"
        case .save: "bookmark"
        case .download: "arrow.down.circle"
        case .watched: "eye"
        case .share: "square.and.arrow.up"
        case .copyLink: "link"
        case .copyAtTime: "timer"
        case .note: "note.text"
        }
    }
}
