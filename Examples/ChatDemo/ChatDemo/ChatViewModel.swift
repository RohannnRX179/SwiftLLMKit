import Foundation
import Observation
import SwiftLLMKit

/// One row in the chat.
struct ChatItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case user(String)
        case assistant(text: String, isStreaming: Bool, footer: String?)
        case tool(name: String, arguments: String, result: String?)
        case notice(String, isError: Bool)
    }

    let id = UUID()
    var kind: Kind
}

/// Sends messages through `LLMClient` and turns its `StreamEvent`s into chat rows.
@MainActor
@Observable
final class ChatViewModel {
    private(set) var items: [ChatItem] = []
    /// Changes on Clear, so the view starts a fresh scroll view instead of keeping the old offset.
    private(set) var conversationID = UUID()
    var input = ""
    /// Starter prompts for the empty chat. A `let` never changes, so Observation doesn't track it.
    let suggestions = ChatConstants.suggestions
    //isStreaming is are active cconversyion flag
    var isStreaming: Bool { task != nil }

    /// True while a request runs but no answer text is arriving yet: the model is reasoning,
    /// or a tool is running. Reasoning models can spend a second or two here.
    var isThinking: Bool {
        guard isStreaming else { return false }
        if case .assistant(_, true, _) = items.last?.kind { return false }
        return true
    }

    let settings: AppSettings
    private var history: [Message] = []  // What the model sees on every request.
    private var task: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }
    
    
    //First send function that gets triggered to ai
    func send(_ text: String? = nil) {
        print("Input test ===\(input)")
        let prompt = (text ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, task == nil else { return }
        input = ""

        items.append(ChatItem(kind: .user(prompt)))
        history.append(.user(prompt))

        let client = settings.makeClient(for: prompt)
        let messages = history
        task = Task {
            await stream(client: client, messages: messages)
            task = nil
        }
    }

    /// Cancels the running request. The network connection is closed by SwiftLLMKit.
    func stop() {
        task?.cancel()
    }

    func clear() {
        stop()
        items.removeAll()
        history.removeAll()
        conversationID = UUID()
    }

    
    //This is the main fucntion that calls the model
    private func stream(client: LLMClient, messages: [Message]) async {
        var fullReply = ""        // Everything the assistant said, for the history.
        var segment = ""          // Text since the last tool call (one bubble).
        var bubbleIndex: Int?     // The assistant bubble being filled.

        do {
            let events = client.stream(messages: messages, tools: [DemoTools.weather],
                                       system: ChatConstants.systemPrompt)
            for try await event in events {
                switch event {
                case .text(let delta):
                    fullReply += delta
                    segment += delta
                    if let index = bubbleIndex {
                        items[index].kind = .assistant(text: segment, isStreaming: true, footer: nil)
                    } else {
                        items.append(ChatItem(kind: .assistant(text: segment, isStreaming: true, footer: nil)))
                        bubbleIndex = items.count - 1
                    }

                case .toolCall(let call):
                    finishBubble(bubbleIndex, footer: nil)
                    bubbleIndex = nil
                    segment = ""
                    items.append(ChatItem(kind: .tool(name: call.name, arguments: call.arguments.description, result: nil)))

                case .toolResult(let result):
                    if let index = items.lastIndex(where: {
                        if case .tool(_, _, nil) = $0.kind { true } else { false }
                    }), case .tool(let name, let arguments, _) = items[index].kind {
                        items[index].kind = .tool(name: name, arguments: arguments,
                                                  result: result.isError ? "Error: \(result.content)" : result.content)
                    }

                case .done(let usage, let stop):
                    let footer = "\(usage.inputTokens) in · \(usage.outputTokens) out · \(Self.describe(stop))"
                    if bubbleIndex != nil {
                        finishBubble(bubbleIndex, footer: footer)
                    }
                    // Never end silently: a reasoning model can spend the whole token budget
                    // thinking and stop before writing any answer text.
                    if stop == .maxTokens {
                        let detail = fullReply.isEmpty
                            ? "The model used its whole token budget (\(usage.outputTokens) tokens) thinking and never started the answer."
                            : "The answer was cut off at the token limit (\(usage.outputTokens) tokens)."
                        items.append(ChatItem(kind: .notice(detail, isError: true)))
                    } else if fullReply.isEmpty {
                        items.append(ChatItem(kind: .notice("The model finished without any text (\(footer)).", isError: true)))
                    }
                }
            }

            if Task.isCancelled {
                finishBubble(bubbleIndex, footer: nil)
                items.append(ChatItem(kind: .notice("Stopped", isError: false)))
            }
            // Keep the history valid: every user message is followed by an assistant message.
            history.append(.assistant(fullReply.isEmpty ? "(no answer)" : fullReply))
        } catch {
            finishBubble(bubbleIndex, footer: nil)
            items.append(ChatItem(kind: .notice(Self.friendlyMessage(for: error), isError: true)))
            history.removeLast()  // Drop the failed user message so it can be retried.
        }
    }

    private func finishBubble(_ index: Int?, footer: String?) {
        guard let index, case .assistant(let text, _, _) = items[index].kind else { return }
        items[index].kind = .assistant(text: text, isStreaming: false, footer: footer)
    }

    static func describe(_ stop: StopReason) -> String {
        switch stop {
        case .endTurn: "finished"
        case .toolUse: "tool use"
        case .maxTokens: "cut off (token limit)"
        case .pauseTurn: "paused"
        case .refusal: "refused"
        case .other(let raw): raw
        }
    }

    /// Turns typed `LLMError`s into something a user can act on.
    static func friendlyMessage(for error: any Error) -> String {
        guard let error = error as? LLMError else { return error.localizedDescription }
        switch error {
        case .missingAPIKey:
            return "No API key yet. Add your Groq key in Settings, or switch to the mock provider."
        case .authentication:
            return "Groq rejected the API key. Check it in Settings."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Rate limited by Groq. Try again in \(Int(retryAfter.components.seconds) + 1)s."
            }
            return "Rate limited by Groq. Wait a moment and try again."
        case .overloaded, .server:
            return "Groq is having trouble right now. Try again shortly."
        case .network(let message):
            return "Network problem: \(message)"
        case .notFound:
            return "Unknown model. Check the model name in Settings."
        case .refusal:
            return "The model declined to answer."
        case .invalidRequest(let message):
            return "Invalid request: \(message)"
        case .decoding(let message):
            return "Couldn't read the response: \(message)"
        case .keychain(let status):
            return "Keychain error (\(status))."
        case .toolLoopLimitExceeded:
            return "The model called tools too many times."
        }
    }
}
