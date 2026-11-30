import Foundation
import Testing
@testable import SwiftLLMKit

private final class TraceRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ProviderTraceEvent] = []
    var events: [ProviderTraceEvent] { lock.withLock { stored } }
    func record(_ event: ProviderTraceEvent) { lock.withLock { stored.append(event) } }
}

private let secret = "sk-test-SUPER-SECRET-123"

private func tracedProvider(_ responses: [MockURLProtocol.Response]) -> (OpenAICompatibleProvider, TraceRecorder) {
    let mock = MockURLProtocol.make(responses)
    let recorder = TraceRecorder()
    let provider = OpenAICompatibleProvider(
        endpoint: OpenAICompatibleEndpoint(baseURL: mock.baseURL),
        key: .store(InMemoryKeyStore(["k": secret]), account: "k"),
        session: mock.session,
        trace: recorder.record)
    return (provider, recorder)
}

@Suite("Provider tracing")
struct ProviderTraceTests {
    @Test func traceShowsRequestRawEventsAndDecodedEventsInOrder() async throws {
        let (provider, recorder) = tracedProvider([.init(body: sse(
            #"{"choices":[{"delta":{"content":"Hi"}}]}"#,
            #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#,
            "[DONE]"
        ))])
        _ = try await LLMClient(provider: provider, model: "m").complete("Hello")

        let kinds = recorder.events.map { event -> String in
            switch event {
            case .request: "request"
            case .response(let status, _): "response \(status)"
            case .serverSentEvent: "sse"
            case .decoded(let e): "decoded \(e)"
            case .errorBody: "errorBody"
            }
        }
        #expect(kinds == [
            "request", "response 200",
            "sse", "decoded text(\"Hi\")",
            "sse", "sse",
            "decoded done(SwiftLLMKit.Usage(inputTokens: 0, outputTokens: 0), SwiftLLMKit.StopReason.endTurn)",
        ])
    }

    @Test func traceRedactsTheKeyButKeepsTheBody() async throws {
        let (provider, recorder) = tracedProvider([.init(body: sse(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#))])
        _ = try await LLMClient(provider: provider, model: "m").complete("What's my balance?")

        guard case .request(_, _, let headers, let body) = try #require(recorder.events.first) else {
            Issue.record("First trace event should be the request")
            return
        }
        #expect(headers["Authorization"] == "[REDACTED]")
        #expect(String(decoding: body, as: UTF8.self).contains("What's my balance?"))
        #expect(!String(describing: recorder.events).contains(secret))
    }

    @Test func traceIncludesErrorBody() async throws {
        let (provider, recorder) = tracedProvider([.init(status: 401, body: Data(#"{"error":{"message":"bad key"}}"#.utf8))])
        await #expect(throws: LLMError.authentication("bad key")) {
            _ = try await LLMClient(provider: provider, model: "m").complete("x")
        }
        let hasErrorBody = recorder.events.contains { if case .errorBody = $0 { true } else { false } }
        #expect(hasErrorBody)
    }

    @Test(arguments: ["Authorization", "x-api-key", "X-Auth-Token", "Cookie", "client-secret"])
    func secretHeadersAreRedacted(name: String) {
        #expect(TraceRedaction.redact([name: "value", "Content-Type": "application/json"])
            == [name: "[REDACTED]", "Content-Type": "application/json"])
    }

    @Test func rateLimitHeadersAreNotRedacted() {
        let headers = ["x-ratelimit-remaining-tokens": "5800", "x-ratelimit-reset-tokens": "2s"]
        #expect(TraceRedaction.redact(headers) == headers)
    }
}
