import CryptoKit
import FlowShared
import Foundation

/// Android's AI channel filter (AiSList), from mac/SharedCore.
enum SharedAiList {
    struct Channel: Identifiable, Sendable {
        let id: String
        let name: String
    }

    struct State: Sendable {
        var version: Int32 = 0
        /// Nil before the first download.
        var channelCount: Int?
        var updatedAt: Foundation.Date?
        var hidden: [Channel] = []
        var hiddenCount = 0
        var hiddenSince: Foundation.Date?
    }

    /// The two things the list client needs from the system: signature and hash checks.
    private final class Crypto: NSObject, AiListCrypto {
        func verifyEd25519(publicKey: String, message: String, signature: String) -> Bool {
            guard let key = Data(base64Encoded: publicKey).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
                  let message = Data(base64Encoded: message), let signature = Data(base64Encoded: signature) else { return false }
            return key.isValidSignature(signature, for: message)
        }

        func sha256Hex(data: String) -> String {
            guard let bytes = Data(base64Encoded: data) else { return "" }
            return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }
    }

    static func start() async throws {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await FlowAiList.shared.start(directory: directory.path, crypto: Crypto())
    }

    static func configure(block: Bool, warn: Bool, allowed: String, sourceUrl: String, sourceKey: String,
                          subscribed: [String]) async throws {
        try await FlowAiList.shared.configure(blockEnabled: block, warnEnabled: warn, allowedJson: allowed,
                                              sourceUrl: sourceUrl, sourceKey: sourceKey, subscribedIds: subscribed)
    }

    static func nextState(after version: Int32) async throws -> State {
        let next = try await FlowAiList.shared.nextState(after: version)
        return State(
            version: next.version,
            channelCount: next.channelCount < 0 ? nil : Int(next.channelCount),
            updatedAt: next.updatedAtMs > 0 ? Foundation.Date(timeIntervalSince1970: Double(next.updatedAtMs) / 1000) : nil,
            hidden: next.hidden.map { Channel(id: $0.id, name: $0.name) },
            hiddenCount: Int(next.hiddenCount),
            hiddenSince: next.hiddenSinceMs > 0 ? Foundation.Date(timeIntervalSince1970: Double(next.hiddenSinceMs) / 1000) : nil)
    }

    static func warns(_ channelId: String) -> Bool { FlowAiList.shared.warns(channelId: channelId) }

    /// "BLOCK", "WARN" or "".
    static func verdict(_ channelId: String, handle: String?) -> String {
        FlowAiList.shared.verdict(channelId: channelId, handle: handle)
    }

    static func allowedChannels(_ json: String) -> [Channel] {
        FlowAiList.shared.allowedChannels(json: json).map { Channel(id: $0.id, name: $0.name) }
    }

    static func allowing(_ json: String, id: String, name: String, handle: String?) -> String {
        FlowAiList.shared.allowing(json: json, id: id, name: name, handle: handle)
    }

    static func disallowing(_ json: String, id: String) -> String {
        FlowAiList.shared.disallowing(json: json, id: id)
    }

    /// The host of a custom list server, or "" for Flow's own.
    static func sourceHost(url: String, key: String) -> String { FlowAiList.shared.sourceHost(url: url, key: key) }

    static func isValidSource(url: String, key: String) -> Bool { FlowAiList.shared.isValidSource(url: url, key: key) }

    static func resetHidden() async throws { try await FlowAiList.shared.resetHidden() }
}
