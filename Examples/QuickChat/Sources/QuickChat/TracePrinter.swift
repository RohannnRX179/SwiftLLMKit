import Foundation
import SwiftLLMKit

/// Prints every stage of a request in colour, so you can see what goes over the wire:
///
///   ① request JSON  →  ② HTTP status + headers  →  ③ raw SSE events  →  ④ decoded StreamEvents
///
/// Long runs of "reasoning" chunks (the model thinking) are collapsed into one line.
final class TracePrinter: @unchecked Sendable {
    private let lock = NSLock()
    private var round = 0
    private var eventNumber = 0
    private var hiddenReasoning = 0
    private let color = isatty(STDOUT_FILENO) != 0

    // ANSI colours.
    private func paint(_ text: String, _ code: String) -> String { color ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text }
    private func cyan(_ s: String) -> String { paint(s, "36") }
    private func yellow(_ s: String) -> String { paint(s, "33") }
    private func green(_ s: String) -> String { paint(s, "32") }
    private func magenta(_ s: String) -> String { paint(s, "35") }
    private func dim(_ s: String) -> String { paint(s, "2") }
    private func bold(_ s: String) -> String { paint(s, "1") }

    func handle(_ event: ProviderTraceEvent) {
        lock.withLock {
            switch event {
            case .request(let method, let url, let headers, let body):
                round += 1
                eventNumber = 0
                hiddenReasoning = 0
                print(bold("\n━━━ ① REQUEST (round \(round)) ━━━  app → server"))
                print(cyan("\(method) \(url.absoluteString)"))
                for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
                    print(cyan("\(name): \(value)"))
                }
                print(cyan(prettyJSON(body)))

            case .response(let status, let headers):
                print(bold("\n━━━ ② RESPONSE HEADERS ━━━  server → app"))
                print(yellow("HTTP \(status)"))
                let interesting = headers.filter {
                    let name = $0.key.lowercased()
                    return name == "content-type" || name.hasPrefix("x-ratelimit") || name == "retry-after"
                }
                for (name, value) in interesting.sorted(by: { $0.key < $1.key }) {
                    print(yellow("\(name): \(value)"))
                }
                print(bold("\n━━━ ③ RAW STREAM (server-sent events)  →  ④ DECODED ━━━"))

            case .serverSentEvent(let sse):
                eventNumber += 1
                describe(sse)

            case .decoded(let streamEvent):
                flushReasoning()
                print(green("      ④ → .\(streamEvent)".replacingOccurrences(of: "SwiftLLMKit.", with: "")))

            case .errorBody(let data):
                print(magenta("error body: \(String(decoding: data, as: UTF8.self))"))
            }
        }
    }

    /// Call after the stream ends, before printing the final answer.
    func finish() {
        lock.withLock { flushReasoning() }
    }

    private func describe(_ sse: ServerSentEvent) {
        let label = "③ #\(eventNumber)"
        if sse.data == "[DONE]" {
            flushReasoning()
            print(magenta("\(label) data: [DONE]") + dim("   ← end of stream"))
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: Data(sse.data.utf8)) as? [String: Any] else {
            print(magenta("\(label) data: \(sse.data)"))
            return
        }

        // Show the very first chunk in full so you can see the whole envelope.
        if eventNumber == 1 {
            print(magenta("\(label) data: \(sse.data)"))
            print(dim("      (every chunk has this envelope; below we only show the interesting part)"))
            return
        }

        let choice = (object["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any] ?? [:]
        let finish = choice?["finish_reason"] as? String

        if delta["reasoning"] != nil, (delta["content"] as? String ?? "").isEmpty, finish == nil {
            if hiddenReasoning == 0 {
                print(dim("\(label) delta: \(compactJSON(delta))   ← model 'thinking', not part of the answer"))
            }
            hiddenReasoning += 1
            return
        }
        flushReasoning()

        var parts: [String] = []
        if !delta.isEmpty { parts.append("delta: \(compactJSON(delta))") }
        if let finish { parts.append("finish_reason: \"\(finish)\"") }
        if let usage = object["usage"] as? [String: Any] {
            let summary = ["prompt_tokens", "completion_tokens"].compactMap { key in usage[key].map { "\"\(key)\":\($0)" } }
            parts.append("usage: {\(summary.joined(separator: ","))}")
        }
        if parts.isEmpty { parts.append("delta: {}") }
        print(magenta("\(label) \(parts.joined(separator: "  "))"))
    }

    private func flushReasoning() {
        if hiddenReasoning > 1 {
            print(dim("      … \(hiddenReasoning - 1) more reasoning chunks (ignored by the decoder)"))
        }
        hiddenReasoning = 0
    }

    private func prettyJSON(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                       options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return String(decoding: data, as: UTF8.self) }
        return String(decoding: pretty, as: UTF8.self)
    }

    private func compactJSON(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "\(object)" }
        return String(decoding: data, as: UTF8.self)
    }

    // Used by main.swift for the tool step and the final answer.
    func toolStep(_ text: String) { lock.withLock { print(bold("\n━━━ ⚙︎ TOOL (your Swift code) ━━━\n") + text) } }
    func header(_ text: String) -> String { bold(text) }
}
