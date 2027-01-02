import FlowCore
import FlowShared
import Foundation

/// Kotlin's view of the keys and the WebDAV login, which FlowCore keeps in the Keychain.
final class SyncKeychain: NSObject, SecretSlot {
    private let store: SyncKeyStore

    init(_ store: SyncKeyStore = SyncKeyStore()) {
        self.store = store
    }

    func read() async throws -> String? { try store.read() }

    func write(value: String) async throws { try store.write(value) }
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
