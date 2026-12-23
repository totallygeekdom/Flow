import Foundation
import FlowShared

/// Android's Translate, through the shared core's server client.
enum Translator {
    static var usesServer: Bool { FlowTranslation.shared.usesServer() }

    /// The text nil when the server couldn't translate; the whole answer nil without a server.
    static func translate(_ text: String) async -> (text: String?, host: String)? {
        guard let found = try? await FlowTranslation.shared.translate(text: text) else { return nil }
        return (found.text, found.host)
    }

    static func isValidAddress(_ address: String) -> Bool {
        FlowTranslation.shared.normalizeUrl(input: address) != nil
    }
}
