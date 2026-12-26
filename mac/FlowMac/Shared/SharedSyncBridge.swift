import FlowShared
import Foundation
import Security

/// The device's sync keys, in the Keychain. Android keeps them in its Keystore.
final class SyncKeychain: NSObject, SecretSlot {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.aedev.flow.mac.sync",
        kSecAttrAccount as String: "device-keys",
    ]

    /// Nil only when there are no keys. Any other failure throws: answering nil would make new
    /// keys, which would silently take this Mac out of its group.
    func read() async throws -> String? {
        var query = Self.item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    func write(value: String) async throws {
        let data = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(Self.item as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            var new = Self.item.merging(data) { _, value in value }
            new[kSecAttrLabel as String] = "Flow Mac sync keys"
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func delete() {
        SecItemDelete(item as CFDictionary)
    }

    private struct KeychainError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "The Keychain refused Flow's sync keys: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")"
        }
    }
}

/// What Kotlin's sync reads and writes: the library, always on the main actor.
final class SyncLibrary: NSObject, LibraryHost {
    private let library: LibraryModel

    init(library: LibraryModel) {
        self.library = library
    }

    func records() async throws -> [String: [String]]? {
        await library.syncRecords()
    }

    func apply(merged: [String: [String]]) async throws -> [String: [String]]? {
        try await library.applySynced(merged)
    }
}

/// Hands the pairing code and the six digits to the screen.
final class SyncPairingScreen: NSObject, PairingScreen {
    private let code: @MainActor @Sendable (String) -> Void
    private let matches: @MainActor @Sendable (String) async -> Bool

    init(code: @escaping @MainActor @Sendable (String) -> Void,
         matches: @escaping @MainActor @Sendable (String) async -> Bool) {
        self.code = code
        self.matches = matches
    }

    func showCode(qr: String) {
        Task { @MainActor [code] in code(qr) }
    }

    func confirm(digits: String) async throws -> KotlinBoolean {
        KotlinBoolean(bool: await matches(digits))
    }
}
