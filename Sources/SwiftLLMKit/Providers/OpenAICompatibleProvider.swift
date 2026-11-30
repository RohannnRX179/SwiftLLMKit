import Foundation

/// A server that speaks the OpenAI Chat Completions format.
///
/// Many providers use this format, so one provider covers all of them: just change the base URL.
public struct OpenAICompatibleEndpoint: Sendable {
    public var baseURL: URL
    /// The JSON field for the token limit. Newer servers use `max_completion_tokens`, older ones `max_tokens`.
    public var maxTokensParameter: String
    /// Whether to ask for token usage in the stream (`stream_options.include_usage`).
    public var includeUsage: Bool
    /// Extra headers sent with every request. Never put an API key here; use `APIKey`.
    public var headers: [String: String]

    public init(
        baseURL: URL,
        maxTokensParameter: String = "max_completion_tokens",
        includeUsage: Bool = true,
        headers: [String: String] = [:]
    ) {
        self.baseURL = baseURL
        self.maxTokensParameter = maxTokensParameter
        self.includeUsage = includeUsage
        self.headers = headers
    }

    /// OpenAI (`https://api.openai.com/v1`).
    public static let openAI = OpenAICompatibleEndpoint(baseURL: URL(string: "https://api.openai.com/v1")!)

    /// Groq (`https://api.groq.com/openai/v1`). Has a free tier.
    public static let groq = OpenAICompatibleEndpoint(baseURL: URL(string: "https://api.groq.com/openai/v1")!)

    /// Google Gemini's OpenAI-compatible endpoint. Has a free tier.
    public static let gemini = OpenAICompatibleEndpoint(
        baseURL: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")!,
        maxTokensParameter: "max_tokens")

    /// A local Ollama server. Free, runs offline, and needs no API key.
    public static func ollama(baseURL: URL = URL(string: "http://localhost:11434/v1")!) -> OpenAICompatibleEndpoint {
        OpenAICompatibleEndpoint(baseURL: baseURL, maxTokensParameter: "max_tokens")
    }

    var chatCompletionsURL: URL { baseURL.appendingPathComponent("chat/completions") }
}

/// Streams from any OpenAI-compatible server: OpenAI, Groq, Gemini, Ollama and others.
///
/// ```swift
/// let client = LLMClient(provider: .groq(key: .keychain("groq")), model: "openai/gpt-oss-20b")
/// ```
///
/// The key is read from `APIKey` at request time, sent only in the `Authorization` header, and
/// never logged or included in errors.
public struct OpenAICompatibleProvider: LLMProvider {
    public let endpoint: OpenAICompatibleEndpoint
    private let key: APIKey?
    private let session: URLSession
    private let trace: ProviderTracer?

    /// - Parameters:
    ///   - endpoint: Which server to talk to.
    ///   - key: Where to find the API key, or `nil` for servers that don't need one (like Ollama).
    ///   - session: The `URLSession` to use. Tests pass one with a mock `URLProtocol`.
    ///   - trace: Optional callback that sees every request, raw stream event and decoded event.
    ///     Secret headers are redacted. For debugging only.
    public init(
        endpoint: OpenAICompatibleEndpoint,
        key: APIKey?,
        session: URLSession = .shared,
        trace: ProviderTracer? = nil
    ) {
        self.endpoint = endpoint
        self.key = key
        self.session = session
        self.trace = trace
    }

    public func stream(_ request: LLMRequest) -> AsyncThrowingStream<StreamEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await send(request) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.normalize(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func send(_ request: LLMRequest, emit: (StreamEvent) -> Void) async throws {
        let urlRequest = try makeURLRequest(for: request)
        if let trace {
            trace(.request(
                method: urlRequest.httpMethod ?? "POST",
                url: urlRequest.url ?? endpoint.chatCompletionsURL,
                headers: TraceRedaction.redact(urlRequest.allHTTPHeaderFields ?? [:]),
                body: urlRequest.httpBody ?? Data()))
        }
        let (bytes, response) = try await session.bytes(for: urlRequest)

        guard let http = response as? HTTPURLResponse else {
            throw LLMError.network("The server's response wasn't HTTP")
        }
        trace?(.response(status: http.statusCode,
                         headers: TraceRedaction.redact(TraceRedaction.stringHeaders(http.allHeaderFields))))
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 64 * 1024 { break }
            }
            trace?(.errorBody(body))
            throw HTTPErrorMapper.error(status: http.statusCode, headers: http.allHeaderFields, body: body)
        }

        let emitAndTrace: (StreamEvent) -> Void = { event in
            trace?(.decoded(event))
            emit(event)
        }
        var parser = SSEParser()
        var decoder = OpenAIStreamDecoder()
        for try await byte in bytes {
            guard let event = parser.push(byte) else { continue }
            trace?(.serverSentEvent(event))
            try decoder.handle(event).forEach(emitAndTrace)
            if decoder.isDone { break }
        }
        if !decoder.isDone, let event = parser.finish() {
            trace?(.serverSentEvent(event))
            try decoder.handle(event).forEach(emitAndTrace)
        }
        try Task.checkCancellation()
        try decoder.finish().forEach(emitAndTrace)
    }

    func makeURLRequest(for request: LLMRequest) throws -> URLRequest {
        var urlRequest = URLRequest(url: endpoint.chatCompletionsURL)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (name, value) in endpoint.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        if let key {
            urlRequest.setValue("Bearer \(try key.resolve())", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = try JSONEncoder().encode(OpenAIRequestEncoder.body(for: request, endpoint: endpoint))
        return urlRequest
    }

    /// Turns cancellation into `CancellationError` and transport failures into `LLMError.network`.
    static func normalize(_ error: any Error) -> any Error {
        if error is LLMError || error is CancellationError { return error }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return CancellationError() }
            return LLMError.network(urlError.localizedDescription)
        }
        return LLMError.network(String(describing: error))
    }
}

extension LLMProvider where Self == OpenAICompatibleProvider {
    /// Any OpenAI-compatible server.
    public static func openAICompatible(
        _ endpoint: OpenAICompatibleEndpoint, key: APIKey?, session: URLSession = .shared,
        trace: ProviderTracer? = nil
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(endpoint: endpoint, key: key, session: session, trace: trace)
    }

    /// OpenAI. Reads the key from the Keychain account `"openai"` by default.
    public static func openAI(
        key: APIKey = .keychain("openai"), trace: ProviderTracer? = nil
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(endpoint: .openAI, key: key, trace: trace)
    }

    /// Groq (free tier). Reads the key from the Keychain account `"groq"` by default.
    public static func groq(
        key: APIKey = .keychain("groq"), trace: ProviderTracer? = nil
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(endpoint: .groq, key: key, trace: trace)
    }

    /// Google Gemini (free tier). Reads the key from the Keychain account `"gemini"` by default.
    public static func gemini(
        key: APIKey = .keychain("gemini"), trace: ProviderTracer? = nil
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(endpoint: .gemini, key: key, trace: trace)
    }

    /// A local Ollama server. No key needed.
    public static func ollama(
        baseURL: URL = URL(string: "http://localhost:11434/v1")!, trace: ProviderTracer? = nil
    ) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(endpoint: .ollama(baseURL: baseURL), key: nil, trace: trace)
    }
}

// MARK: - Request encoding

enum OpenAIRequestEncoder {
    static func body(for request: LLMRequest, endpoint: OpenAICompatibleEndpoint) throws -> JSONValue {
        var body: [String: JSONValue] = [
            "model": .string(request.model),
            "stream": true,
            "messages": .array(try messages(for: request)),
            endpoint.maxTokensParameter: .number(Double(request.maxTokens)),
        ]
        if endpoint.includeUsage {
            body["stream_options"] = ["include_usage": true]
        }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map(tool))
        }
        return .object(body)
    }

    static func messages(for request: LLMRequest) throws -> [JSONValue] {
        var result: [JSONValue] = []
        if let system = request.system, !system.isEmpty {
            result.append(["role": "system", "content": .string(system)])
        }
        for message in request.messages {
            switch message.role {
            case .user:
                // Tool results become separate "tool" messages, which must come first.
                for block in message.content {
                    if case .toolResult(let toolResult) = block {
                        result.append([
                            "role": "tool",
                            "tool_call_id": .string(toolResult.toolCallID),
                            "content": .string(toolResult.content),
                        ])
                    }
                }
                let text = message.text
                if !text.isEmpty {
                    result.append(["role": "user", "content": .string(text)])
                }
            case .assistant:
                var object: [String: JSONValue] = ["role": "assistant"]
                let text = message.text
                object["content"] = text.isEmpty ? .null : .string(text)
                let calls = try message.content.compactMap { block -> JSONValue? in
                    guard case .toolUse(let call) = block else { return nil }
                    return [
                        "id": .string(call.id),
                        "type": "function",
                        "function": ["name": .string(call.name), "arguments": .string(try jsonString(call.arguments))],
                    ]
                }
                if !calls.isEmpty { object["tool_calls"] = .array(calls) }
                result.append(.object(object))
            }
        }
        return result
    }

    static func tool(_ definition: ToolDefinition) -> JSONValue {
        var function: [String: JSONValue] = [
            "name": .string(definition.name),
            "description": .string(definition.description),
            "parameters": definition.inputSchema,
        ]
        if definition.strict { function["strict"] = true }
        return ["type": "function", "function": .object(function)]
    }

    static func jsonString(_ value: JSONValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}

// MARK: - Stream decoding

/// Turns OpenAI-style `chat.completion.chunk` events into `StreamEvent`s.
///
/// - Text arrives in `choices[0].delta.content`.
/// - Tool calls arrive in pieces in `delta.tool_calls[i]`: the first piece has the `id` and
///   `name`, later pieces append to `arguments`. They're collected by `index` and parsed only
///   once complete.
/// - `finish_reason` arrives on the last choice chunk; `usage` may come in a later chunk with no
///   choices, so `.done` is only emitted at the very end.
/// - Reasoning models (like gpt-oss) also stream `delta.reasoning`, which is ignored.
struct OpenAIStreamDecoder {
    private struct PartialToolCall {
        var id = ""
        var name = ""
        var arguments = ""
    }

    private var toolCalls: [Int: PartialToolCall] = [:]
    private var finishReason: String?
    private var sawRefusal = false
    private var usage = Usage.zero
    private(set) var isDone = false

    mutating func handle(_ event: ServerSentEvent) throws -> [StreamEvent] {
        let data = event.data.trimmingCharacters(in: .whitespacesAndNewlines)
        if data == "[DONE]" {
            isDone = true
            return []
        }
        guard !data.isEmpty else { return [] }

        let chunk: Chunk
        do {
            chunk = try JSONDecoder().decode(Chunk.self, from: Data(data.utf8))
        } catch {
            throw LLMError.decoding("Couldn't parse a stream chunk: \(error)")
        }
        if let apiError = chunk.error {
            throw LLMError.server(status: 200, message: apiError.message ?? "Unknown error in stream")
        }
        if let chunkUsage = chunk.usage {
            usage = Usage(inputTokens: chunkUsage.promptTokens ?? 0, outputTokens: chunkUsage.completionTokens ?? 0)
        }

        var events: [StreamEvent] = []
        for choice in chunk.choices ?? [] {
            if let delta = choice.delta {
                if let content = delta.content, !content.isEmpty {
                    events.append(.text(content))
                }
                if let refusal = delta.refusal, !refusal.isEmpty {
                    sawRefusal = true
                }
                for piece in delta.toolCalls ?? [] {
                    let index = piece.index ?? 0
                    var call = toolCalls[index] ?? PartialToolCall()
                    if let id = piece.id, !id.isEmpty { call.id = id }
                    if let name = piece.function?.name, !name.isEmpty { call.name = name }
                    call.arguments += piece.function?.arguments ?? ""
                    toolCalls[index] = call
                }
            }
            if let reason = choice.finishReason {
                finishReason = reason
            }
        }
        return events
    }

    /// Call when the stream ends. Emits the finished tool calls, then `.done`.
    mutating func finish() throws -> [StreamEvent] {
        guard let finishReason else {
            throw LLMError.network("The stream ended before the model finished")
        }

        var events: [StreamEvent] = []
        for index in toolCalls.keys.sorted() {
            let partial = toolCalls[index]!
            let raw = partial.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
            let arguments: JSONValue
            do {
                arguments = raw.isEmpty ? [:] : try JSONValue(parsing: Data(raw.utf8))
            } catch {
                throw LLMError.decoding("Tool '\(partial.name)' arguments aren't valid JSON")
            }
            events.append(.toolCall(ToolCall(id: partial.id, name: partial.name, arguments: arguments)))
        }

        let stop: StopReason = sawRefusal ? .refusal : Self.stopReason(finishReason)
        events.append(.done(usage, stop))
        toolCalls.removeAll()
        return events
    }

    static func stopReason(_ reason: String) -> StopReason {
        switch reason {
        case "stop": .endTurn
        case "tool_calls", "function_call": .toolUse
        case "length": .maxTokens
        case "content_filter": .refusal
        default: .other(reason)
        }
    }

    // Wire format. Only the fields we use; everything else is ignored.
    private struct Chunk: Decodable {
        let choices: [Choice]?
        let usage: UsagePayload?
        let error: ErrorPayload?
    }

    private struct Choice: Decodable {
        let delta: Delta?
        let finishReason: String?
        enum CodingKeys: String, CodingKey {
            case delta
            case finishReason = "finish_reason"
        }
    }

    private struct Delta: Decodable {
        let content: String?
        let refusal: String?
        let toolCalls: [ToolCallPiece]?
        enum CodingKeys: String, CodingKey {
            case content, refusal
            case toolCalls = "tool_calls"
        }
    }

    private struct ToolCallPiece: Decodable {
        let index: Int?
        let id: String?
        let function: FunctionPiece?
    }

    private struct FunctionPiece: Decodable {
        let name: String?
        let arguments: String?
    }

    private struct UsagePayload: Decodable {
        let promptTokens: Int?
        let completionTokens: Int?
        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
        }
    }

    private struct ErrorPayload: Decodable {
        let message: String?
    }
}
