// A terminal chat that streams answers from Groq and can call one tool.
//
// Setup (once):  security add-generic-password -U -s SwiftLLMKit -a groq -w
// Run:           cd Examples/QuickChat && ./run.sh            (no Keychain pop-up)
// See the wire:  ./run.sh --trace
//
// run.sh reads the key with the `security` tool (which created it, so macOS doesn't ask) and
// hands it to this process in GROQ_API_KEY. Without it, the app falls back to reading the
// Keychain itself, which makes macOS ask for permission after every rebuild.

import Foundation
import SwiftLLMKit

let traceMode = CommandLine.arguments.contains("--trace")
let tracer = TracePrinter()

struct WeatherInput: Decodable, Sendable { let city: String }

let weather = Tool(
    name: "get_weather",
    description: "Current weather for a city.",
    inputSchema: ["type": "object", "properties": ["city": ["type": "string"]], "required": ["city"]]
) { (input: WeatherInput) in
    let result = "31°C and sunny in \(input.city)"  // A real app would call a weather API here.
    if traceMode {
        tracer.toolStep("get_weather(city: \"\(input.city)\")  returned  \"\(result)\"\n"
            + "LLMClient now sends this back to the model in a new request ↓")
    }
    return result
}

let client = LLMClient(
    provider: .groq(
        key: .firstAvailable([.environment("GROQ_API_KEY"), .keychain("groq")]),
        trace: traceMode ? tracer.handle : nil),
    model: "openai/gpt-oss-20b"
)
var history: [Message] = []

print("SwiftLLMKit QuickChat: Groq · openai/gpt-oss-20b\(traceMode ? " · TRACE MODE" : "")")
print("Try \"weather in Pune?\". Ctrl-D to quit.\n")

while true {
    print("you › ", terminator: "")
    guard let input = readLine() else { break }  // Ctrl-D quits.
    let line = input.trimmingCharacters(in: .whitespaces)
    if line.isEmpty { continue }
    history.append(.user(line))

    if !traceMode { print("ai  › ", terminator: "") }
    var reply = ""
    do {
        for try await event in client.stream(messages: history, tools: [weather], system: "Be concise.") {
            switch event {
            case .text(let delta):
                reply += delta
                if !traceMode {  // In trace mode the tracer already shows every piece.
                    print(delta, terminator: "")
                    fflush(stdout)
                }
            case .toolCall(let call):
                if !traceMode { print("[calling \(call.name) \(call.arguments)] ", terminator: "") }
            case .toolResult(let result):
                if !traceMode { print("[got: \(result.content)] ", terminator: "") }
            case .done(let usage, let stop):
                if traceMode {
                    tracer.finish()
                    print(tracer.header("\n━━━ ⑤ WHAT THE APP SHOWS THE USER ━━━"))
                    print("ai  › \(reply)")
                    print("     (\(usage.inputTokens) in / \(usage.outputTokens) out tokens, \(stop))\n")
                } else {
                    print("\n     (\(usage.inputTokens) in / \(usage.outputTokens) out tokens, \(stop))\n")
                }
            }
        }
        history.append(.assistant(reply))
    } catch {
        print("\n     error: \(error)\n")
        history.removeLast()
    }
}
