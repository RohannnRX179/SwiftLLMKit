import Foundation
import Testing
@testable import SwiftLLMKit

private let testKey = APIKey.store(InMemoryKeyStore(["test": "sk-test-not-a-real-key"]), account: "test")

private func provider(_ responses: [MockURLProtocol.Response], key: APIKey? = testKey)
    -> (OpenAICompatibleProvider, () -> [URLRequest])
{
    let mock = MockURLProtocol.make(responses)
    let provider = OpenAICompatibleProvider(endpoint: OpenAICompatibleEndpoint(baseURL: mock.baseURL), key: key,
                                            session: mock.session)
    return (provider, mock.requests)
}

private func json(_ request: URLRequest) throws -> JSONValue {
    try JSONValue(parsing: try #require(request.httpBody))
}

private func field(_ value: JSONValue, _ path: String...) -> JSONValue? {
    path.reduce(Optional(value)) { current, key in
        if case .object(let object) = current { return object[key] }
        if case .array(let array) = current, let index = Int(key), array.indices.contains(index) { return array[index] }
        return nil
    }
}

@Suite("OpenAICompatibleProvider")
struct OpenAICompatibleProviderTests {
    @Test func streamsRecordedResponseThroughHTTP() async throws {
        let (provider, _) = provider([.init(body: try Fixture.data("openai_text"))])
        let client = LLMClient(provider: provider, model: "openai/gpt-oss-20b")
        #expect(try await client.complete("Say hello in exactly five words.") == "Hello world, how are you?")
    }

    @Test func sendsCorrectHeadersAndBody() async throws {
        let (provider, requests) = provider([.init(body: sse(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#))])
        let client = LLMClient(provider: provider, model: "my-model", maxTokens: 300)
        let tool = Tool(name: "get_weather", description: "Weather", inputSchema: ["type": "object"]) { (_: ToolCall) in "" }
        _ = try await client.complete(messages: [.user("Hi")], tools: [tool], system: "Be brief.")

        let request = try #require(requests().first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-not-a-real-key")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let body = try json(request)
        #expect(field(body, "model") == "my-model")
        #expect(field(body, "stream") == true)
        #expect(field(body, "max_completion_tokens") == 300)
        #expect(field(body, "stream_options", "include_usage") == true)
        #expect(field(body, "messages") == [["role": "system", "content": "Be brief."], ["role": "user", "content": "Hi"]])
        #expect(field(body, "tools", "0", "type") == "function")
        #expect(field(body, "tools", "0", "function", "name") == "get_weather")
        #expect(field(body, "tools", "0", "function", "parameters") == ["type": "object"])
        #expect(field(body, "tool_choice") == nil)
        #expect(field(body, "temperature") == nil)
    }

    @Test func fullToolLoopOverHTTP() async throws {
        let (provider, requests) = provider([
            .init(body: try Fixture.data("openai_tool_call")),
            .init(body: sse(#"{"choices":[{"delta":{"content":"It's 31°C in Pune."},"finish_reason":"stop"}]}"#)),
        ])
        struct Input: Decodable, Sendable { let city: String }
        let tool = Tool(name: "get_weather", description: "Weather", inputSchema: ["type": "object"]) { (input: Input) in
            "31°C in \(input.city)"
        }
        let answer = try await LLMClient(provider: provider, model: "m")
            .complete(messages: [.user("What is the weather in Pune?")], tools: [tool])
        #expect(answer.text == "It's 31°C in Pune.")

        // Second request: user → assistant(tool_calls) → tool(result).
        let messages = try #require(field(try json(requests()[1]), "messages"))
        let callID = "fc_76ffd671-2840-404a-b6a4-a97cca64dea6"
        #expect(field(messages, "1", "role") == "assistant")
        #expect(field(messages, "1", "content") == .null)
        #expect(field(messages, "1", "tool_calls", "0", "id") == .string(callID))
        #expect(field(messages, "1", "tool_calls", "0", "function", "arguments") == #"{"city":"Pune"}"#)
        #expect(field(messages, "2") == ["role": "tool", "tool_call_id": .string(callID), "content": "31°C in Pune"])
    }

    @Test func noKeyMeansNoAuthorizationHeader() async throws {
        let (provider, requests) = provider([.init(body: sse(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#))], key: nil)
        _ = try await LLMClient(provider: provider, model: "m").complete("x")
        #expect(requests().first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func missingKeyFailsBeforeAnyNetworkCall() async throws {
        let (provider, requests) = provider([], key: .store(InMemoryKeyStore(), account: "groq"))
        await #expect(throws: LLMError.self) {
            _ = try await LLMClient(provider: provider, model: "m").complete("x")
        }
        #expect(requests().isEmpty)
    }

    @Test(arguments: [
        (400, [String: String](), LLMError.invalidRequest("bad things")),
        (401, [:], .authentication("bad things")),
        (404, [:], .notFound("bad things")),
        (429, ["retry-after": "2"], .rateLimited(retryAfter: .seconds(2))),
        (429, [:], .rateLimited(retryAfter: nil)),
        (500, [:], .server(status: 500, message: "bad things")),
        (503, [:], .overloaded),
    ])
    func httpErrorsMapToTypedErrors(status: Int, headers: [String: String], expected: LLMError) async throws {
        let body = Data(#"{"error":{"message":"bad things","type":"x"}}"#.utf8)
        let (provider, _) = provider([.init(status: status, headers: headers, body: body)])
        await #expect(throws: expected) {
            _ = try await LLMClient(provider: provider, model: "m").complete("x")
        }
    }

    @Test func errorsNeverContainTheKey() async throws {
        let body = Data(#"{"error":{"message":"Invalid API Key"}}"#.utf8)
        let (provider, _) = provider([.init(status: 401, body: body)])
        do {
            _ = try await LLMClient(provider: provider, model: "m").complete("x")
            Issue.record("Expected an error")
        } catch {
            #expect(!String(describing: error).contains("sk-test-not-a-real-key"))
        }
    }

    @Test func ollamaUsesMaxTokensAndNoKey() throws {
        let provider = OpenAICompatibleProvider.ollama()
        let request = try provider.makeURLRequest(for: LLMRequest(model: "llama3", messages: [.user("x")], maxTokens: 50))
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try JSONValue(parsing: try #require(request.httpBody))
        #expect(field(body, "max_tokens") == 50)
    }
}
