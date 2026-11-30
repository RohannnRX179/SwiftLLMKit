import Foundation
import Testing
@testable import SwiftLLMKit

@Suite("OpenAI stream decoding")
struct OpenAIStreamDecoderTests {
    // Recorded from Groq (openai/gpt-oss-20b).

    @Test func recordedTextStream() throws {
        let events = try decodeOpenAIStream(Fixture.data("openai_text"))
        #expect(events.text == "Hello world, how are you?")
        #expect(events.last == .done(Usage(inputTokens: 78, outputTokens: 179), .endTurn))
    }

    @Test func recordedStreamIgnoresReasoning() throws {
        // The model "thinks" for ~170 tokens first; none of that may leak into the answer text.
        let events = try decodeOpenAIStream(Fixture.data("openai_text"))
        #expect(!events.text.contains("User"))
    }

    @Test func recordedLengthStreamStopsWithMaxTokens() throws {
        let events = try decodeOpenAIStream(Fixture.data("openai_length"))
        #expect(events.last == .done(Usage(inputTokens: 78, outputTokens: 200), .maxTokens))
    }

    @Test func recordedToolCallStream() throws {
        let events = try decodeOpenAIStream(Fixture.data("openai_tool_call"))
        #expect(events == [
            .toolCall(ToolCall(id: "fc_76ffd671-2840-404a-b6a4-a97cca64dea6", name: "get_weather", arguments: ["city": "Pune"])),
            .done(Usage(inputTokens: 130, outputTokens: 33), .toolUse),
        ])
    }

    // Synthetic edge cases.

    @Test func toolArgumentsArrivingInFragmentsAreJoined() throws {
        let events = try decodeOpenAIStream(sse(
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"get_weather","arguments":"{\"ci"}}]}}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"ty\": \"Pu"}}]}}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":1,"id":"b","function":{"name":"get_time","arguments":""}}]}}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"ne\"}"}}]}}]}"#,
            #"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#,
            "[DONE]"
        ))
        #expect(events == [
            .toolCall(ToolCall(id: "a", name: "get_weather", arguments: ["city": "Pune"])),
            .toolCall(ToolCall(id: "b", name: "get_time", arguments: [:])),
            .done(.zero, .toolUse),
        ])
    }

    @Test func invalidToolArgumentsThrow() {
        #expect(throws: LLMError.self) {
            try decodeOpenAIStream(sse(
                #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"t","arguments":"{\"broken"}}]}}]}"#,
                #"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#
            ))
        }
    }

    @Test func usageInLaterChunkIsKeptNotAdded() throws {
        let events = try decodeOpenAIStream(sse(
            #"{"choices":[{"delta":{"content":"Hi"},"finish_reason":"stop"}],"usage":{"prompt_tokens":5,"completion_tokens":1}}"#,
            #"{"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":1}}"#,
            "[DONE]"
        ))
        #expect(events == [.text("Hi"), .done(Usage(inputTokens: 5, outputTokens: 1), .endTurn)])
    }

    @Test(arguments: [
        ("stop", StopReason.endTurn), ("tool_calls", .toolUse), ("length", .maxTokens),
        ("content_filter", .refusal), ("something_new", .other("something_new")),
    ])
    func finishReasons(raw: String, expected: StopReason) {
        #expect(OpenAIStreamDecoder.stopReason(raw) == expected)
    }

    @Test func refusalDeltaBecomesRefusal() throws {
        let events = try decodeOpenAIStream(sse(
            #"{"choices":[{"delta":{"refusal":"I can't help with that."}}]}"#,
            #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#
        ))
        #expect(events.last == .done(.zero, .refusal))
    }

    @Test func errorInsideStreamThrows() {
        #expect(throws: LLMError.self) {
            try decodeOpenAIStream(sse(#"{"error":{"message":"overloaded"}}"#))
        }
    }

    @Test func streamCutOffBeforeFinishThrows() {
        #expect(throws: LLMError.network("The stream ended before the model finished")) {
            try decodeOpenAIStream(sse(#"{"choices":[{"delta":{"content":"Hel"}}]}"#))
        }
    }
}
