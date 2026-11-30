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
