import Foundation
import Observation
import SwiftLLMKit

/// Which backend the demo talks to.
enum ProviderChoice: String, CaseIterable, Identifiable {
    case groq
    case mock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .groq: "Groq (live)"
        case .mock: "Mock (offline)"
        }
    }
}

/// User settings, plus saving and deleting the API key in the Keychain.
///
/// The key is never shown, logged or stored anywhere except the Keychain. A production app
/// shouldn't hold a key at all: it should call your own server through a proxy provider.
@MainActor
@Observable
final class AppSettings {
    static let keychainAccount = "groq"
    static let defaultModel = "openai/gpt-oss-20b"

    var provider: ProviderChoice {
        didSet { UserDefaults.standard.set(provider.rawValue, forKey: "provider") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "model") }
    }
    /// Debug builds: print every request and response to the Xcode console.
    var logTraffic: Bool {
        didSet { UserDefaults.standard.set(logTraffic, forKey: "logTraffic") }
    }
    private(set) var hasKey = false

    private let keyStore = KeychainKeyStore()

    init() {
        provider = ProviderChoice(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .groq
        model = UserDefaults.standard.string(forKey: "model") ?? Self.defaultModel
        logTraffic = UserDefaults.standard.object(forKey: "logTraffic") as? Bool ?? true
        refreshKeyStatus()
    }

    /// Where the provider looks for the key. Debug builds also accept GROQ_API_KEY from the
    /// launch environment, so the key can be passed in without typing it into the simulator.
    var apiKey: APIKey {
        #if DEBUG
        .firstAvailable([.environment("GROQ_API_KEY"), .keychain(Self.keychainAccount)])
        #else
        .keychain(Self.keychainAccount)
        #endif
    }

    var keySourceDescription: String {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["GROQ_API_KEY"], !value.isEmpty {
            return "From launch environment (debug)"
        }
        #endif
        return hasKey ? "Saved in Keychain" : "Not set"
    }

    func saveKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try keyStore.save(trimmed, account: Self.keychainAccount)
        refreshKeyStatus()
    }

    func deleteKey() throws {
        try keyStore.delete(account: Self.keychainAccount)
        refreshKeyStatus()
    }

    func refreshKeyStatus() {
        hasKey = ((try? keyStore.load(account: Self.keychainAccount)) ?? nil) != nil
    }

    private var tracer: ProviderTracer? {
        #if DEBUG
        logTraffic ? consoleTrace.tracer : nil
        #else
        nil
        #endif
    }

    #if DEBUG
    private let consoleTrace = ConsoleTrace()
    #endif

    /// Builds a client for the current settings.
    func makeClient(for prompt: String) -> LLMClient {
        switch provider {
        case .groq:
            // Reasoning models (like gpt-oss) think before answering, and thinking counts toward
            // the limit. The package default of 1024 is too small for long answers.
            LLMClient(provider: .groq(key: apiKey, trace: tracer), model: model, maxTokens: 4096)
        case .mock:
            LLMClient(provider: DemoMock.provider(for: prompt), model: "mock")
        }
    }
}
