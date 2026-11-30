import Foundation
import Security

/// Stores API keys in the Keychain as generic passwords.
///
/// Keys are saved with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`: readable only while the
/// device is unlocked, and never included in backups or synced to other devices.
///
/// ```swift
/// // Once, for example from a settings screen where the user pastes their key:
/// try KeychainKeyStore().save(pastedKey, account: "groq")
///
/// // Then, everywhere else:
/// let key: APIKey = .keychain("groq")   // pass this to a provider
/// ```
public struct KeychainKeyStore: KeyStore {
    public static let defaultService = "SwiftLLMKit"

    /// Groups this package's keys in the Keychain.
    public let service: String

    public init(service: String = KeychainKeyStore.defaultService) {
        self.service = service
    }

    public func save(_ key: String, account: String) throws {
        let data = Data(key.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        var status = SecItemUpdate(baseQuery(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let query = baseQuery(account).merging(attributes) { _, new in new }
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LLMError.keychain(status: status) }
    }

    public func load(account: String) throws -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return nil }
            return String(decoding: data, as: UTF8.self)
        case errSecItemNotFound:
            return nil
        default:
            throw LLMError.keychain(status: status)
        }
    }

    public func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw LLMError.keychain(status: status)
        }
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
