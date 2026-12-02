#if DEBUG
import Foundation
import SwiftLLMKit

/// Prints every request and response to the Xcode console (debug builds only).
///
///     ▶ REQUEST  – method, URL, headers (key redacted), pretty JSON body
///     ◀ RESPONSE – HTTP status and rate-limit headers
///     ◀ data:    – raw server-sent events (reasoning chunks collapsed)
///     → decoded  – the StreamEvent SwiftLLMKit produced from them
///
/// Uses `print`, so it shows in Xcode's console, not in Console.app. The request body contains the
/// user's prompt: never ship tracing in a release build.
final class ConsoleTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var round = 0
    private var eventNumber = 0
    private var hiddenReasoning = 0

    var tracer: ProviderTracer {
        { [self] event in lock.withLock { handle(event) } }
    }

    private func handle(_ event: ProviderTraceEvent) {
        switch event {
        case .request(let method, let url, let headers, let body):
            round += 1
            eventNumber = 0
            hiddenReasoning = 0
            print("\n━━━━━━━━ SwiftLLMKit ▶ REQUEST (round \(round)) ━━━━━━━━")
            print("\(method) \(url.absoluteString)")
            for (name, value) in headers.sorted(by: { $0.key < $1.key }) { print("\(name): \(value)") }
            print(Self.prettyJSON(body))

        case .response(let status, let headers):
            print("━━━━━━━━ ◀ RESPONSE HTTP \(status) ━━━━━━━━")
            for (name, value) in headers.sorted(by: { $0.key < $1.key })
            where name.lowercased().hasPrefix("x-ratelimit") || name.lowercased() == "retry-after" {
                print("\(name): \(value)")
            }

        case .serverSentEvent(let sse):
            eventNumber += 1
            describe(sse)

        case .decoded(let streamEvent):
            flushReasoning()
            print("   → .\(streamEvent)".replacingOccurrences(of: "SwiftLLMKit.", with: ""))

        case .errorBody(let data):
            print("◀ error body: \(String(decoding: data, as: UTF8.self))")
        }
    }

    private func describe(_ sse: ServerSentEvent) {
        if sse.data == "[DONE]" {
            flushReasoning()
            print("◀ #\(eventNumber) data: [DONE]   (end of stream)")
            return
        }
        guard eventNumber > 1,
              let object = try? JSONSerialization.jsonObject(with: Data(sse.data.utf8)) as? [String: Any]
        else {
            print("◀ #\(eventNumber) data: \(sse.data)")  // First chunk in full, to show the envelope.
            return
        }
        let choice = (object["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any] ?? [:]
        let finish = choice?["finish_reason"] as? String

        if delta["reasoning"] != nil, (delta["content"] as? String ?? "").isEmpty, finish == nil {
            if hiddenReasoning == 0 { print("◀ #\(eventNumber) delta: \(Self.compactJSON(delta))   (model thinking)") }
            hiddenReasoning += 1
            return
        }
        flushReasoning()
        var parts: [String] = []
        if !delta.isEmpty { parts.append("delta: \(Self.compactJSON(delta))") }
        if let finish { parts.append("finish_reason: \(finish)") }
        if let usage = object["usage"] as? [String: Any] {
            parts.append("usage: in \(usage["prompt_tokens"] ?? "?") / out \(usage["completion_tokens"] ?? "?")")
        }
        print("◀ #\(eventNumber) \(parts.isEmpty ? "delta: {}" : parts.joined(separator: "  "))")
    }

    private func flushReasoning() {
        if hiddenReasoning > 1 { print("   … \(hiddenReasoning - 1) more reasoning chunks (ignored by the decoder)") }
        hiddenReasoning = 0
    }

    private static func prettyJSON(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                       options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return String(decoding: data, as: UTF8.self) }
        return String(decoding: pretty, as: UTF8.self)
    }

    private static func compactJSON(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "\(object)" }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
