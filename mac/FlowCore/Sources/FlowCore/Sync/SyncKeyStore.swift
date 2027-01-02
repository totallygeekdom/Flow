#if canImport(Security)
import Foundation
import Security

/// The device's sync keys, or a WebDAV folder's login, in the Keychain. Android keeps both sealed by its Keystore.
public struct SyncKeyStore: Sendable {
    public struct Failure: LocalizedError {
        public let status: OSStatus
        public var errorDescription: String? {
            "The Keychain refused Flow's sync keys: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")"
        }
    }

    private let service: String
    private let account: String

    /// The account a WebDAV folder's login is kept under.
    public static let webDavAccount = "webdav-login"

    public init(service: String = "io.github.aedev.flow.mac.sync", account: String = "device-keys") {
        self.service = service
        self.account = account
    }

    private var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// Nil only when there are no keys. Any other failure throws: answering nil would make new
    /// keys, which would silently take this Mac out of its group.
    public func read() throws -> String? {
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    public func write(_ value: String) throws {
        let data = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(item as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            var new = item.merging(data) { _, value in value }
            new[kSecAttrLabel as String] = account == Self.webDavAccount ? "Flow Mac WebDAV login" : "Flow Mac sync keys"
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func delete() {
        SecItemDelete(item as CFDictionary)
    }
}
#endif
