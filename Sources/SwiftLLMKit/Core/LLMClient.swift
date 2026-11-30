/// The entry point to SwiftLLMKit.
///
/// Create one client per provider and model, then stream answers:
/// ```swift
/// let client = LLMClient(provider: .mock(reply: "Hello there!"), model: "demo")
///
/// for try await event in client.stream(messages: [.user("Hi")]) {
///     switch event {
///     case .text(let delta):        print(delta, terminator: "")
///     case .toolCall(let call):     print("\n→ calling \(call.name)")
///     case .toolResult(let result): print("← \(result.content)")
///     case .done(let usage, let stop): print("\n\(usage.outputTokens) tokens, \(stop)")
///     }
/// }
/// ```
///
/// When the model calls one of your `tools`, the client runs it, sends the result back and
/// keeps going, until the model finishes or `maxToolRounds` is reached.
///
/// Cancel the task that iterates the stream (or `break` out of the loop) to stop the request.
public struct LLMClient: Sendable {
    public let model: String
    /// Upper limit on tokens the model may generate per round.
    public var maxTokens: Int
    /// How many times the model may call tools before the client gives up.
    public var maxToolRounds: Int

    private let provider: any LLMProvider

    public init<Provider: LLMProvider>(
        provider: Provider,
        model: String,
        maxTokens: Int = 1024,
        maxToolRounds: Int = 8
    ) {
        self.provider = provider
        self.model = model
        self.maxTokens = maxTokens
        self.maxToolRounds = maxToolRounds
    }

    /// Streams the model's answer as it's generated.
    ///
    /// - Parameters:
    ///   - messages: The conversation so far. The last message is usually from the user.
    ///   - tools: Functions the model may ask your app to run.
    ///   - system: Instructions for the model that apply to the whole conversation.
    /// - Returns: A stream of events that ends with exactly one `.done`, or throws an `LLMError`.
    public func stream(
        messages: [Message],
        tools: [Tool] = [],
        system: String? = nil
    ) -> AsyncThrowingStream<StreamEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await runLoop(messages: messages, tools: tools, system: system) {
                        continuation.yield($0)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Waits for the whole answer and returns it.
    public func complete(
        messages: [Message],
        tools: [Tool] = [],
        system: String? = nil
    ) async throws -> Completion {
        var text = ""
        for try await event in stream(messages: messages, tools: tools, system: system) {
            switch event {
            case .text(let delta):
                text += delta
            case .done(let usage, let stop):
                return Completion(text: text, usage: usage, stopReason: stop)
            case .toolCall, .toolResult:
                break
            }
        }
        try Task.checkCancellation()
        throw LLMError.network("The stream ended before the answer was complete")
    }

    /// Sends one user prompt and returns the answer's text.
    public func complete(_ prompt: String, system: String? = nil) async throws -> String {
        try await complete(messages: [.user(prompt)], system: system).text
    }

    // MARK: - Agent loop

    private func runLoop(
        messages: [Message],
        tools: [Tool],
        system: String?,
        emit: (StreamEvent) -> Void
    ) async throws {
        var conversation = messages
        var totalUsage = Usage.zero
        let toolsByName = Dictionary(tools.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

        for round in 0...maxToolRounds {
            let request = LLMRequest(
                model: model,
                system: system,
                messages: conversation,
                tools: tools.map(\.definition),
                maxTokens: maxTokens
            )

            var text = ""
            var calls: [ToolCall] = []
            var stopReason: StopReason?

            for try await event in provider.stream(request) {
                switch event {
                case .text(let delta):
                    text += delta
                    emit(.text(delta))
                case .toolCall(let call):
                    calls.append(call)
                    emit(.toolCall(call))
                case .done(let usage, let stop):
                    totalUsage += usage
                    stopReason = stop
                case .toolResult:
                    break  // Providers don't produce tool results.
                }
            }
            try Task.checkCancellation()

            guard let stopReason else {
                throw LLMError.network("The provider's stream ended without a stop reason")
            }
            if stopReason == .refusal { throw LLMError.refusal }

            guard stopReason == .toolUse, !calls.isEmpty else {
                emit(.done(totalUsage, stopReason))
                return
            }
            guard round < maxToolRounds else {
                throw LLMError.toolLoopLimitExceeded(maxToolRounds)
            }

            // Record what the model said, run each tool, and send the results back.
            let assistantBlocks = (text.isEmpty ? [] : [ContentBlock.text(text)]) + calls.map(ContentBlock.toolUse)
            conversation.append(Message(role: .assistant, content: assistantBlocks))

            var resultBlocks: [ContentBlock] = []
            for call in calls {
                let result = await run(call, with: toolsByName[call.name])
                try Task.checkCancellation()
                emit(.toolResult(result))
                resultBlocks.append(.toolResult(result))
            }
            conversation.append(Message(role: .user, content: resultBlocks))
        }
    }

    /// Runs a tool. Failures go back to the model as an error result so it can recover.
    private func run(_ call: ToolCall, with tool: Tool?) async -> ToolResult {
        guard let tool else {
            return ToolResult(toolCallID: call.id, content: "Unknown tool '\(call.name)'.", isError: true)
        }
        do {
            return ToolResult(toolCallID: call.id, content: try await tool.handler(call))
        } catch {
            return ToolResult(toolCallID: call.id, content: "Tool failed: \(error)", isError: true)
        }
    }
}
