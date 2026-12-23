import SwiftUI

/// What can open beside the video (or over the lower page), as on Android.
enum VideoPanel {
    case comments, description, chapters
}

/// A panel's title, close button and scrolling content.
struct VideoPanelFrame<Content: View>: View {
    let title: String
    /// Nil for what the side column shows by itself and can't be closed.
    let onClose: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let onClose {
                    IconButton("Close", systemImage: "xmark", action: onClose)
                        .buttonStyle(.plain)
                        .clickable()
                }
            }
            .padding(12)
            Divider()
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
    }
}

/// A short look at something under the video. Click it to open it in full.
struct PreviewCard: View {
    let title: String
    let subtitle: String?
    let text: String?
    let lines: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                if let text {
                    Text(text).lineLimit(lines).multilineTextAlignment(.leading)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}
