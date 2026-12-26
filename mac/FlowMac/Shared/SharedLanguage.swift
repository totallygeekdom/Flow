import SwiftUI
import FlowShared

/// Android's Language & region settings that reach the shared engine.
enum Language {
    /// Sends the chosen content language with every YouTube request.
    static func apply() { FlowLanguage.shared.apply() }

    /// A video's title in its own language, or nil when YouTube won't say.
    static func originalTitle(videoId: String) async -> String? {
        try? await FlowOriginalTitles.shared.title(videoId: videoId)
    }

    /// YouTube's content languages with their own names, as Android lists them.
    static var contentLanguages: [(tag: String, name: String)] {
        FlowLanguage.shared.contentLanguages.map { tag in
            let locale = Locale(identifier: tag)
            return (tag: tag, name: locale.localizedString(forIdentifier: tag)?.capitalized(with: locale) ?? tag)
        }
    }
}

/// A video's title: in its own language with "Original titles" on, otherwise [fallback].
struct VideoTitle: View {
    let videoId: String
    let fallback: String
    /// False where something else chose the title (DeArrow).
    var allowsOriginal = true

    @AppStorage("originalTitles") private var original = false
    @State private var found: (id: String, title: String)?

    private var wanted: Bool { original && allowsOriginal && !videoId.hasPrefix("local") }

    var body: some View {
        Text(shown)
            .task(id: "\(videoId) \(wanted)") {
                guard wanted, let title = try? await FlowOriginalTitles.shared.title(videoId: videoId) else { return }
                found = (videoId, title)
            }
    }

    private var shown: String {
        guard wanted else { return fallback }
        if let found, found.id == videoId { return found.title }
        return FlowOriginalTitles.shared.cached(videoId: videoId) ?? fallback
    }
}
