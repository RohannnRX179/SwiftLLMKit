/// Everything a provider needs to make one request to a model.
public struct LLMRequest: Sendable, Equatable {
    public var model: String
    public var system: String?
    public var messages: [Message]
    public var tools: [ToolDefinition]
    public var maxTokens: Int

    public init(
        model: String,
        system: String? = nil,
        messages: [Message],
        tools: [ToolDefinition] = [],
        maxTokens: Int
    ) {
        self.model = model
        self.system = system
        self.messages = messages
        self.tools = tools
        self.maxTokens = maxTokens
    }
}

/// A backend that can stream a model's answer: Anthropic, OpenAI-compatible, your own proxy, or a mock.
///
/// A provider handles **one** request: it sends it, turns the response into `StreamEvent`s
/// (`.text`, `.toolCall`, then exactly one `.done`), and finishes. It never runs tools;
/// `LLMClient` does that and calls the provider again.
///
/// Cancelling the consuming task must cancel the network request.
public protocol LLMProvider: Sendable {
    func stream(_ request: LLMRequest) -> AsyncThrowingStream<StreamEvent, any Error>
}
