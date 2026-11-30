/// Who wrote a message.
public enum Role: String, Sendable, Equatable, Codable {
    case user
    case assistant
}

/// One piece of a message: plain text, a tool call from the model, or the result you send back.
public enum ContentBlock: Sendable, Equatable {
    case text(String)
    case toolUse(ToolCall)
    case toolResult(ToolResult)
}

/// A single turn in a conversation.
///
/// Most of the time you only need the shortcuts:
/// ```swift
/// let messages: [Message] = [.user("Hi!"), .assistant("Hello."), .user("What's 2 + 2?")]
/// ```
public struct Message: Sendable, Equatable {
    public var role: Role
    public var content: [ContentBlock]

    public init(role: Role, content: [ContentBlock]) {
        self.role = role
        self.content = content
    }

    /// A user message containing plain text.
    public static func user(_ text: String) -> Message {
        Message(role: .user, content: [.text(text)])
    }

    /// An assistant message containing plain text, for replaying earlier turns.
    public static func assistant(_ text: String) -> Message {
        Message(role: .assistant, content: [.text(text)])
    }

    /// All text blocks joined together.
    public var text: String {
        content.reduce(into: "") { result, block in
            if case .text(let text) = block { result += text }
        }
    }
}
