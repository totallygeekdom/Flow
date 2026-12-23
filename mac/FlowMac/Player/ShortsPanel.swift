import SwiftUI
import FlowCore

/// The panel beside the Shorts player: a Short's comments, or its description.
struct ShortsPanel: View {
    enum Kind: String {
        case comments = "Comments"
        case description = "Description"
    }

    let kind: Kind
    let short: Video
    let info: ShortInfo?
    let close: () -> Void

    @Environment(PlayerController.self) private var controller

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(kind.rawValue).font(.headline)
                Spacer()
                IconButton("Close", systemImage: "xmark", action: close)
                    .buttonStyle(.plain)
                    .clickable()
            }
            .padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch kind {
                    case .comments: comments
                    case .description: description
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var comments: some View {
        if info?.commentsTurnedOff == true {
            Text("Comments are turned off.").foregroundStyle(.secondary)
        } else if let token = info?.commentsToken {
            CommentsSection(videoId: short.id, token: token, isShort: true)
        } else if controller.info?.video.id == short.id, let token = controller.commentsToken {
            // The Short's own panel came without them: use the watch page's, as Android does.
            CommentsSection(videoId: short.id, token: token)
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var description: some View {
        Text(short.title).font(.title3.bold()).selectableText()
        HStack {
            if let views = short.viewCount { Text("\(views.formatted()) views") }
            if let published = short.publishedText { Text(published) }
        }
        .foregroundStyle(.secondary)
        if let text = info?.description, !text.isEmpty {
            LinkedText(text: text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
