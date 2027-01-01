import FlowCore
import SwiftUI

/// A click here opens the video's page. Every list's video goes through this, and every other way
/// of opening one through `AppState.open`, so how a video opens is decided in these two places.
struct VideoLink<Content: View>: View {
    let video: Video
    @ViewBuilder let content: Content

    @Environment(AppState.self) private var appState

    init(_ video: Video, @ViewBuilder content: () -> Content) {
        self.video = video
        self.content = content()
    }

    var body: some View {
        Button {
            appState.open(video)
        } label: {
            content.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// A `NavigationLink` that also works on the video's page, which has no stack of its own: the page
/// is added to the one underneath, and the video steps aside into the mini player.
struct PageLink<Value: Hashable, Content: View>: View {
    let value: Value
    @ViewBuilder let content: Content

    @Environment(AppState.self) private var appState
    @Environment(\.isOverStack) private var isOverStack

    init(_ value: Value, @ViewBuilder content: () -> Content) {
        self.value = value
        self.content = content()
    }

    var body: some View {
        if isOverStack {
            Button {
                appState.path.append(value)
            } label: {
                content.contentShape(Rectangle())
            }
        } else {
            NavigationLink(value: value) { content }
        }
    }
}
