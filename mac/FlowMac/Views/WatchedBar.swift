import SwiftUI

/// Red bar along the bottom of a thumbnail showing how much you've watched,
/// like YouTube and Flow. Shows nothing for videos you haven't started.
struct WatchedBar: View {
    let videoId: String
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let watched = library.watchedFraction(videoId)
        if watched > 0.02 {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.35))
                    Rectangle().fill(.red).frame(width: geometry.size.width * watched)
                }
            }
            .frame(height: 4)
        }
    }
}
