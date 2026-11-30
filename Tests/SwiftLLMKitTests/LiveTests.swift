import Foundation
import Testing
@testable import SwiftLLMKit

/// Real calls to Groq. Off by default so CI and normal runs never touch the network.
/// Uses GROQ_API_KEY if set, otherwise the Keychain. To avoid the Keychain pop-up, run:
///
///     SWIFTLLMKIT_LIVE_TESTS=1 GROQ_API_KEY="$(security find-generic-password -s SwiftLLMKit -a groq -w)" \
///         swift test --filter LiveTests
@Suite("Live (Groq)", .enabled(if: ProcessInfo.processInfo.environment["SWIFTLLMKIT_LIVE_TESTS"] == "1"))
struct LiveTests {
    let client = LLMClient(
        provider: .groq(key: .firstAvailable([.environment("GROQ_API_KEY"), .keychain("groq")])),
        model: "openai/gpt-oss-20b")

    @Test func streamsARealAnswer() async throws {
        let completion = try await client.complete(messages: [.user("Reply with just the word: pong")])
        #expect(completion.stopReason == .endTurn)
        #expect(completion.text.lowercased().contains("pong"))
        #expect(completion.usage.outputTokens > 0)
    }

    @Test func runsARealToolLoop() async throws {
        struct Input: Decodable, Sendable { let city: String }
        let weather = Tool(
            name: "get_weather",
            description: "Current weather for a city.",
            inputSchema: ["type": "object", "properties": ["city": ["type": "string"]], "required": ["city"]]
        ) { (input: Input) in
            "It is 31 degrees Celsius and sunny in \(input.city)."
        }

        var calledTool = false
        var text = ""
        for try await event in client.stream(messages: [.user("What's the weather in Pune? Use the tool.")], tools: [weather]) {
            switch event {
            case .toolCall(let call): calledTool = call.name == "get_weather"
            case .text(let delta): text += delta
            default: break
            }
        }
        #expect(calledTool)
        #expect(text.contains("31"))
    }
}
