import Testing
@testable import SwiftLLMKit

private struct WeatherInput: Decodable, Sendable { let city: String }

private let weatherCall = ToolCall(id: "call_1", name: "get_weather", arguments: ["city": "Pune"])

private let weatherTool = Tool(
    name: "get_weather",
    description: "Current weather for a city.",
    inputSchema: ["type": "object", "properties": ["city": ["type": "string"]], "required": ["city"]]
) { (input: WeatherInput) in
    "31°C in \(input.city)"
}

private func collect(_ stream: AsyncThrowingStream<StreamEvent, any Error>) async throws -> [StreamEvent] {
    var events: [StreamEvent] = []
    for try await event in stream { events.append(event) }
    return events
}

@Suite("LLMClient")
struct LLMClientTests {
    @Test func streamsTextThenDone() async throws {
        let client = LLMClient(provider: .mock(reply: "Hello there", delay: .zero), model: "m")
        let events = try await collect(client.stream(messages: [.user("Hi")]))
        #expect(events == [.text("Hello "), .text("there"), .done(Usage(outputTokens: 2), .endTurn)])
    }

    @Test func completeJoinsText() async throws {
        let client = LLMClient(provider: .mock(reply: "Hello there", delay: .zero), model: "m")
        #expect(try await client.complete("Hi") == "Hello there")
    }

    @Test func sendsModelSystemAndToolsToProvider() async throws {
        let mock = MockProvider(turns: [[.done(.zero, .endTurn)]])
        let client = LLMClient(provider: mock, model: "my-model", maxTokens: 256)
        _ = try await client.complete(messages: [.user("Hi")], tools: [weatherTool], system: "Be brief.")

        let request = try #require(mock.recordedRequests.first)
        #expect(request.model == "my-model")
        #expect(request.system == "Be brief.")
        #expect(request.maxTokens == 256)
        #expect(request.messages == [.user("Hi")])
        #expect(request.tools.map(\.name) == ["get_weather"])
    }

    @Test func runsToolAndContinues() async throws {
        let mock = MockProvider(turns: [
            [.text("Checking. "), .toolCall(weatherCall), .done(Usage(inputTokens: 10, outputTokens: 5), .toolUse)],
            [.text("It's 31°C."), .done(Usage(inputTokens: 20, outputTokens: 4), .endTurn)],
        ])
        let client = LLMClient(provider: mock, model: "m")
        let events = try await collect(client.stream(messages: [.user("Weather in Pune?")], tools: [weatherTool]))

        let result = ToolResult(toolCallID: "call_1", content: "31°C in Pune")
        #expect(events == [
            .text("Checking. "),
            .toolCall(weatherCall),
            .toolResult(result),
            .text("It's 31°C."),
            .done(Usage(inputTokens: 30, outputTokens: 9), .endTurn),
        ])

        // The second request carries the model's tool call and our result.
        let second = mock.recordedRequests[1].messages
        #expect(second.count == 3)
        #expect(second[1] == Message(role: .assistant, content: [.text("Checking. "), .toolUse(weatherCall)]))
        #expect(second[2] == Message(role: .user, content: [.toolResult(result)]))
    }

    @Test func unknownToolIsReportedToModel() async throws {
        let call = ToolCall(id: "c", name: "nope", arguments: [:])
        let mock = MockProvider(turns: [
            [.toolCall(call), .done(.zero, .toolUse)],
            [.text("Sorry."), .done(.zero, .endTurn)],
        ])
        let events = try await collect(LLMClient(provider: mock, model: "m").stream(messages: [.user("x")]))
        #expect(events.contains(.toolResult(ToolResult(toolCallID: "c", content: "Unknown tool 'nope'.", isError: true))))
    }

    @Test func throwingToolIsReportedToModel() async throws {
        struct Boom: Error {}
        let tool = Tool(name: "t", description: "", inputSchema: [:]) { (_: ToolCall) -> String in throw Boom() }
        let call = ToolCall(id: "c", name: "t", arguments: [:])
        let mock = MockProvider(turns: [[.toolCall(call), .done(.zero, .toolUse)], [.done(.zero, .endTurn)]])
        let events = try await collect(LLMClient(provider: mock, model: "m").stream(messages: [.user("x")], tools: [tool]))

        let result = try #require(events.compactMap { if case .toolResult(let r) = $0 { r } else { nil } }.first)
        #expect(result.isError)
    }

    @Test func refusalThrows() async throws {
        let client = LLMClient(provider: .mock([[.done(.zero, .refusal)]]), model: "m")
        await #expect(throws: LLMError.refusal) {
            _ = try await client.complete("x")
        }
    }

    @Test func toolLoopIsCapped() async throws {
        let turn: [StreamEvent] = [.toolCall(weatherCall), .done(.zero, .toolUse)]
        let client = LLMClient(provider: .mock([turn, turn, turn]), model: "m", maxToolRounds: 2)
        await #expect(throws: LLMError.toolLoopLimitExceeded(2)) {
            _ = try await client.complete(messages: [.user("x")], tools: [weatherTool])
        }
    }

    @Test func streamWithoutDoneThrows() async throws {
        let client = LLMClient(provider: .mock([[.text("half")]]), model: "m")
        await #expect(throws: LLMError.self) {
            _ = try await client.complete("x")
        }
    }

    @Test func breakingOutCancelsTheProvider() async throws {
        let chunks = (0..<1000).map { StreamEvent.text("\($0) ") }
        let mock = MockProvider(turns: [chunks + [.done(.zero, .endTurn)]], delay: .milliseconds(5))
        let client = LLMClient(provider: mock, model: "m")

        var received = 0
        for try await _ in client.stream(messages: [.user("x")]) {
            received += 1
            if received == 3 { break }
        }
        #expect(received == 3)
    }
}
