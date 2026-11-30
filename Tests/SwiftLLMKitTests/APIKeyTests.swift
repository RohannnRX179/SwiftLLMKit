import Foundation
import Testing
@testable import SwiftLLMKit

@Suite("API keys")
struct APIKeyTests {
    @Test func resolvesFromStore() throws {
        let store = InMemoryKeyStore(["groq": "test-key"])
        #expect(try APIKey.store(store, account: "groq").resolve() == "test-key")
    }

    @Test func missingKeyThrows() {
        #expect(throws: LLMError.self) {
            try APIKey.store(InMemoryKeyStore(), account: "groq").resolve()
        }
    }

    @Test func blankKeyCountsAsMissing() {
        #expect(throws: LLMError.self) {
            try APIKey.store(InMemoryKeyStore(["a": "  \n"]), account: "a").resolve()
        }
    }

    @Test func missingEnvironmentVariableThrows() {
        #expect(throws: LLMError.self) {
            try APIKey.environment("SWIFTLLMKIT_DEFINITELY_NOT_SET").resolve()
        }
    }

    @Test func firstAvailableUsesFirstSourceThatHasAKey() throws {
        let empty = InMemoryKeyStore()
        let full = InMemoryKeyStore(["groq": "from-store"])
        let key = APIKey.firstAvailable([
            .environment("SWIFTLLMKIT_DEFINITELY_NOT_SET"),
            .store(empty, account: "groq"),
            .store(full, account: "groq"),
        ])
        #expect(try key.resolve() == "from-store")
    }

    @Test func firstAvailableStopsAtFirstHit() throws {
        // The second store would throw if touched; it must never be reached.
        struct ExplodingStore: KeyStore {
            func save(_ key: String, account: String) throws {}
            func load(account: String) throws -> String? { throw LLMError.keychain(status: -128) }
            func delete(account: String) throws {}
        }
        let key = APIKey.firstAvailable([
            .store(InMemoryKeyStore(["a": "first"]), account: "a"),
            .store(ExplodingStore(), account: "a"),
        ])
        #expect(try key.resolve() == "first")
    }

    @Test func firstAvailableReportsEveryPlaceItLooked() {
        let key = APIKey.firstAvailable([.environment("SWIFTLLMKIT_NOT_SET_1"), .environment("SWIFTLLMKIT_NOT_SET_2")])
        #expect(throws: LLMError.missingAPIKey(
            "No API key found in environment variable SWIFTLLMKIT_NOT_SET_1; No API key found in environment variable SWIFTLLMKIT_NOT_SET_2"
        )) {
            try key.resolve()
        }
    }

    @Test func firstAvailablePassesThroughRealErrors() {
        struct DeniedStore: KeyStore {
            func save(_ key: String, account: String) throws {}
            func load(account: String) throws -> String? { throw LLMError.keychain(status: -128) }
            func delete(account: String) throws {}
        }
        #expect(throws: LLMError.keychain(status: -128)) {
            try APIKey.firstAvailable([.store(DeniedStore(), account: "a")]).resolve()
        }
    }

    @Test func keychainSaveLoadUpdateDelete() throws {
        let store = KeychainKeyStore(service: "SwiftLLMKitTests.\(UUID().uuidString)")
        let account = "test"
        defer { try? store.delete(account: account) }

        #expect(try store.load(account: account) == nil)
        try store.save("first", account: account)
        #expect(try store.load(account: account) == "first")
        try store.save("second", account: account)
        #expect(try store.load(account: account) == "second")
        #expect(try APIKey.keychain(account, service: store.service).resolve() == "second")
        try store.delete(account: account)
        #expect(try store.load(account: account) == nil)
    }
}
