import Foundation

/// Where a provider should look up its API key at request time.
///
/// There's deliberately no way to pass a key as a string literal: a key in source code ends up
/// in git and in the app binary, where anyone can extract it.
///
/// ```swift
/// .keychain("groq")             // saved earlier with KeychainKeyStore().save(_:account:)
/// .environment("GROQ_API_KEY")  // macOS tools, tests and CI
/// ```
///
/// Production apps shouldn't hold a key at all: use a proxy provider so your server holds it.
public enum APIKey: Sendable {
    /// Read from the Keychain under `account`.
    case keychain(String, service: String = KeychainKeyStore.defaultService)
    /// Read from an environment variable (for macOS command-line tools, tests and CI).
    case environment(String)
    /// Read from any `KeyStore`, such as an `InMemoryKeyStore` in tests.
    case store(any KeyStore, account: String)

    /// Looks up the key. Throws `LLMError.missingAPIKey` if it isn't there.
    public func resolve() throws -> String {
        let key: String?
        let location: String
        switch self {
        case .keychain(let account, let service):
            key = try KeychainKeyStore(service: service).load(account: account)
            location = "Keychain (service '\(service)', account '\(account)')"
        case .environment(let name):
            key = ProcessInfo.processInfo.environment[name]
            location = "environment variable \(name)"
        case .store(let store, let account):
            key = try store.load(account: account)
            location = "key store (account '\(account)')"
        }
        guard let key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMError.missingAPIKey("No API key found in \(location)")
        }
        return key
    }
}
