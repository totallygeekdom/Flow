import SwiftUI

/// Android's Posts view: recent community posts from the channels under the selected chip,
/// below the same header as the video feed.
struct SubscriptionPostsView<Header: View>: View {
    let scope: [String]?
    let reload: Int
    @ViewBuilder let header: Header

    @Environment(LibraryModel.self) private var library
    @State private var posts: [ChannelPost] = []
    @State private var nextRound: Int? = 0
    @State private var failed = false
    /// What `posts` were loaded for, so coming back to the page keeps them.
    @State private var loaded: String?
    @State private var isWide = false

    private var key: String { "\(reload) \(scope?.joined(separator: ",") ?? "all")" }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                header
                PostColumns(posts: posts, isWide: isWide, opensAuthor: true)
                    .frame(maxWidth: isWide ? 1280 : 760)
                    .padding(.horizontal)
                if failed {
                    VStack(spacing: 8) {
                        Text("Couldn't load community posts").foregroundStyle(.secondary)
                        Button("Retry") { failed = false }.emptyStateButton()
                    }
                    .padding(40)
                } else if let round = nextRound {
                    LoadMoreRow { await load(round) }
                        .id("\(key) \(round)")
                } else if posts.isEmpty {
                    ContentUnavailableView("No posts in the last 30 days", systemImage: "bubble")
                        .padding(40)
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { isWide = $0 }
        .onChange(of: key, initial: true) { _, key in
            guard loaded != key else { return }
            loaded = key
            posts = []
            failed = false
            nextRound = 0
        }
    }

    private func load(_ round: Int) async {
        let asked = key
        do {
            let result = try await library.subscriptions.posts(scope: scope, round: round)
            guard asked == key, !Task.isCancelled else { return }
            if result.allFailed {
                failed = true
                return
            }
            // A post can turn up in two rounds.
            let known = Set(posts.map(\.id))
            posts += result.posts.filter { !known.contains($0.id) }
            nextRound = result.next
        } catch is CancellationError {
        } catch {
            print("Subscription posts failed: \(error)")
            failed = true
        }
    }
}
