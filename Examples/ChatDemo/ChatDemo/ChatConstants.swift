import Foundation

/// Fixed texts used by the chat screen. Change wording here, not in the views.
///
/// An `enum` with no cases can't be created by accident (`ChatConstants()` won't compile),
/// so it works as a namespace for constants.
enum ChatConstants {
    /// Sent with every request as the model's standing instructions.
    static let systemPrompt = "You are a concise assistant in a demo iOS app."

    /// Tappable starter prompts shown while the chat is empty.
    static let suggestions = [
        "What's the weather in Pune?",
        "Explain server-sent events in one sentence.",
        "Compare the weather in Mumbai and Delhi.",
        "Got anything on your mind",
    ]

    enum EmptyState {
        static let title = "Ask anything"
        static let subtitle = "Answers stream in live through SwiftLLMKit. Ask about the weather to watch a tool call."
    }
}
