import Foundation
import SwiftLLMKit

struct WeatherInput: Decodable, Sendable {
    let city: String
}

enum DemoTools {
    /// A fake weather tool. A real app would call a weather API here.
    static let weather = Tool(
        name: "get_weather",
        description: "Current weather for a city.",
        inputSchema: [
            "type": "object",
            "properties": ["city": ["type": "string", "description": "City name, e.g. Pune"]],
            "required": ["city"],
        ]
    ) { (input: WeatherInput) in
        try await Task.sleep(for: .milliseconds(400))  // Pretend to call a network API.
        let temperatures = ["pune": 31, "mumbai": 33, "delhi": 24, "bengaluru": 27]
        let celsius = temperatures[input.city.lowercased()] ?? 29
        return "\(celsius)°C and sunny in \(input.city)"
    }
}

/// Scripted answers so the app works offline, in previews and without a key.
enum DemoMock {
    static func provider(for prompt: String) -> MockProvider {
        if prompt.lowercased().contains("weather") {
            let call = ToolCall(id: "mock_1", name: "get_weather", arguments: ["city": "Pune"])
            return MockProvider(turns: [
                [.toolCall(call), .done(Usage(inputTokens: 40, outputTokens: 12), .toolUse)],
                words("It's **31°C and sunny** in Pune right now.") + [.done(Usage(inputTokens: 60, outputTokens: 11), .endTurn)],
            ], delay: .milliseconds(60))
        }
        let reply = "This is the mock provider, so nothing left your device. Switch to Groq in Settings for real answers."
        return MockProvider(turns: [words(reply) + [.done(Usage(inputTokens: 20, outputTokens: 18), .endTurn)]],
                            delay: .milliseconds(60))
    }

    private static func words(_ text: String) -> [StreamEvent] {
        text.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { index, word in
            .text(index == 0 ? String(word) : " " + word)
        }
    }
}
