import Foundation

/// A provider that plays back scripted events. Use it in tests and SwiftUI previews.
///
/// Each call to `stream(_:)` plays the next turn, so a tool loop can be scripted:
/// ```swift
/// let mock = MockProvider(turns: [
///     [.toolCall(call), .done(.zero, .toolUse)],   // round 1: model calls a tool
///     [.text("It's sunny."), .done(.zero, .endTurn)], // round 2: model answers
/// ])
/// ```
public final class MockProvider: LLMProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var turns: [[StreamEvent]]
    private var requests: [LLMRequest] = []
    private let delay: Duration

    /// - Parameters:
    ///   - turns: One array of events per request, played in order.
    ///   - delay: Pause before each event, to make previews look like real streaming.
    public init(turns: [[StreamEvent]], delay: Duration = .zero) {
        self.turns = turns
        self.delay = delay
    }

    /// Every request this provider received, in order.
    public var recordedRequests: [LLMRequest] {
        lock.withLock { requests }
    }

    public func stream(_ request: LLMRequest) -> AsyncThrowingStream<StreamEvent, any Error> {
        let events: [StreamEvent]? = lock.withLock {
            requests.append(request)
            return turns.isEmpty ? nil : turns.removeFirst()
        }
        let delay = self.delay

        return AsyncThrowingStream { continuation in
            guard let events else {
                continuation.finish(throwing: LLMError.invalidRequest("MockProvider has no more scripted turns"))
                return
            }
            let task = Task {
                for event in events {
                    if delay > .zero { try? await Task.sleep(for: delay) }
                    if Task.isCancelled { break }
                    continuation.yield(event)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension LLMProvider where Self == MockProvider {
    /// A mock that plays back the given turns.
    public static func mock(_ turns: [[StreamEvent]], delay: Duration = .zero) -> MockProvider {
        MockProvider(turns: turns, delay: delay)
    }

    /// A mock that streams `reply` word by word, then finishes.
    public static func mock(reply: String, delay: Duration = .milliseconds(40)) -> MockProvider {
        var chunks: [StreamEvent] = []
        var word = ""
        for character in reply {
            word.append(character)
            if character == " " {
                chunks.append(.text(word))
                word = ""
            }
        }
        if !word.isEmpty { chunks.append(.text(word)) }
        let usage = Usage(inputTokens: 0, outputTokens: chunks.count)
        return MockProvider(turns: [chunks + [.done(usage, .endTurn)]], delay: delay)
    }
}
