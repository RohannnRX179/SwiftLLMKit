/// Something that happened while the model was answering.
public enum StreamEvent: Sendable, Equatable {
    /// A chunk of the answer's text. Append it to what you already have.
    case text(String)
    /// The model asked to run a tool. `LLMClient` runs it for you.
    case toolCall(ToolCall)
    /// The result of a tool call, after it was sent back to the model.
    case toolResult(ToolResult)
    /// The answer is complete.
    case done(Usage, StopReason)
}

/// Token counts for a request (summed across every round of a tool loop).
public struct Usage: Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int

    public init(inputTokens: Int = 0, outputTokens: Int = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }

    public static let zero = Usage()

    public static func + (lhs: Usage, rhs: Usage) -> Usage {
        Usage(inputTokens: lhs.inputTokens + rhs.inputTokens,
              outputTokens: lhs.outputTokens + rhs.outputTokens)
    }

    public static func += (lhs: inout Usage, rhs: Usage) { lhs = lhs + rhs }
}

/// Why the model stopped. Check it before trusting the content.
public enum StopReason: Sendable, Equatable {
    /// The model finished its answer.
    case endTurn
    /// The model wants to run one or more tools.
    case toolUse
    /// The answer hit the `maxTokens` limit and is cut off.
    case maxTokens
    /// The provider paused a long-running turn; send the conversation again to continue.
    case pauseTurn
    /// The model declined to answer. `LLMClient` turns this into `LLMError.refusal`.
    case refusal
    /// A stop reason this version of the package doesn't know yet.
    case other(String)
}

/// The full result of `LLMClient.complete(...)`.
public struct Completion: Sendable, Equatable {
    public var text: String
    public var usage: Usage
    public var stopReason: StopReason

    public init(text: String, usage: Usage, stopReason: StopReason) {
        self.text = text
        self.usage = usage
        self.stopReason = stopReason
    }
}
