import SwiftUI

/// A click here opens the video's page. Every list's video goes through this, and every other way
/// of opening one through `AppState.open`, so how a video opens is decided in these two places.
struct VideoLink<Content: View>: View {
    let video: Video
    @ViewBuilder let content: Content

    init(_ video: Video, @ViewBuilder content: () -> Content) {
        self.video = video
        self.content = content()
    }

    var body: some View {
        NavigationLink(value: video) { content }
    }
}
