import Foundation

/// Somewhere API keys can be saved, read and deleted.
public protocol KeyStore: Sendable {
    func save(_ key: String, account: String) throws
    func load(account: String) throws -> String?
    func delete(account: String) throws
}

/// Stores keys in memory only. Use it in tests and previews.
public final class InMemoryKeyStore: KeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String]

    public init(_ keys: [String: String] = [:]) {
        self.keys = keys
    }

    public func save(_ key: String, account: String) throws {
        lock.withLock { keys[account] = key }
    }

    public func load(account: String) throws -> String? {
        lock.withLock { keys[account] }
    }

    public func delete(account: String) throws {
        lock.withLock { _ = keys.removeValue(forKey: account) }
    }
}
