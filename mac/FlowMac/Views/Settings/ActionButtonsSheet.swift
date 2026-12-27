import SwiftUI
import FlowCore

/// Android's "Action buttons" sheet, opened from Settings > Player & playback: choose and order
/// the buttons under a video.
struct ActionButtonsSheet: View {
    @AppStorage("watchActionOrder") private var order = ""
    @AppStorage("hiddenWatchActions") private var hidden = ""
    @AppStorage("combineShareActions") private var combineShare = true
    @AppStorage("watchActionsIconOnly") private var iconOnly = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    switchRow("One Share button", symbol: "square.and.arrow.up", isOn: $combineShare,
                              summary: "Share also copies the link")
                    switchRow("Icon-only buttons", symbol: "textformat", isOn: $iconOnly)
                }
                Section("Drag to reorder") {
                    ForEach(WatchAction.ordered(order)) { action in
                        switchRow(title(action), symbol: symbol(action), isOn: visibility(action), movable: true)
                    }
                    .onMove { from, to in
                        var actions = WatchAction.ordered(order)
                        actions.move(fromOffsets: from, toOffset: to)
                        order = WatchAction.serialize(actions)
                    }
                }
            }
            HStack {
                Button("Reset") {
                    order = ""
                    hidden = ""
                }
                .disabled(order.isEmpty && hidden.isEmpty)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 400, height: 500)
    }

    /// One line of the list. Fixed columns keep the icons, names and switches aligned.
    private func switchRow(_ title: String, symbol: String, isOn: Binding<Bool>,
                           summary: String? = nil, movable: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading) {
                Text(title)
                if let summary { Text(summary).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if movable {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            }
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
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
        case .background: "Play in Background"
        case .reportAI: "Report AI"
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
        case .background: "headphones"
        case .reportAI: "flag"
        }
    }
}
