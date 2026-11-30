# SwiftLLMKit

[![CI](https://github.com/RohannnRX179/SwiftLLMKit/actions/workflows/ci.yml/badge.svg)](https://github.com/RohannnRX179/SwiftLLMKit/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![Platforms](https://img.shields.io/badge/platforms-iOS%2016%20%7C%20macOS%2013-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

A Swift package that lets iOS and macOS apps talk to LLMs **safely**: streaming
responses, tool calling, retries, and security by default.

> 🚧 Work in progress toward `v0.1.0`. Streaming, tool calling and Keychain keys work today.

## Features (planned for v0.1.0)

- Streaming over server-sent events with `AsyncThrowingStream`
- Tool calling with an agent loop
- Typed errors and retries with exponential backoff, jitter and `retry-after`
- Providers: Anthropic, OpenAI, Proxy (your backend holds the key), Mock
- API keys stored in the Keychain, never in code
- PII redaction before any request, with reversible tokens

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/RohannnRX179/SwiftLLMKit.git", from: "0.1.0"),
]
```

## Quick start (free, with Groq)

1. Get a free API key at [console.groq.com](https://console.groq.com) (no card needed).
2. Save it to your Mac's Keychain. It prompts for the key, so it never lands in your shell history:
   ```bash
   security add-generic-password -U -s SwiftLLMKit -a groq -w
   ```
3. Stream an answer:
   ```swift
   import SwiftLLMKit

   let client = LLMClient(provider: .groq(key: .keychain("groq")), model: "openai/gpt-oss-20b")

   for try await event in client.stream(messages: [.user("What's the weather in Pune?")],
                                        tools: [weatherTool]) {
       switch event {
       case .text(let delta):        print(delta, terminator: "")
       case .toolCall(let call):     print("→ \(call.name) \(call.arguments)")
       case .toolResult(let result): print("← \(result.content)")
       case .done(let usage, let stop): print("\n\(usage.outputTokens) tokens, \(stop)")
       }
   }
   ```
   When the model calls a tool, the client runs your handler, sends the result back and keeps streaming.

Or try it:
- **iPhone app:** open `Examples/ChatDemo/ChatDemo.xcodeproj` and press ⌘R (or run `Examples/ChatDemo/run-sim.sh`)
- **Terminal:** `cd Examples/QuickChat && ./run.sh` (add `--trace` to see the wire)

### Avoiding the Keychain pop-up on macOS

A key saved with the `security` tool can only be read by `security` without asking. Command-line
tools you build get a new code signature on every build, so macOS asks again each time. During
development, let `security` read the key and pass it in an environment variable:

```bash
GROQ_API_KEY="$(security find-generic-password -s SwiftLLMKit -a groq -w)" swift run YourTool
```

```swift
.groq(key: .firstAvailable([.environment("GROQ_API_KEY"), .keychain("groq")]))
```

The key stays in the Keychain at rest, never appears on screen, and is only in that one process's
environment. iOS apps don't have this problem: an app reads its own Keychain items without prompting.

### Providers

| Provider | Code | Key |
|---|---|---|
| Groq (free tier) | `.groq()` | Keychain account `groq` |
| OpenAI | `.openAI()` | Keychain account `openai` |
| Google Gemini (free tier) | `.gemini()` | Keychain account `gemini` |
| Ollama (local) | `.ollama()` | none |
| Any OpenAI-compatible server | `.openAICompatible(endpoint, key:)` | any `APIKey` |
| Tests and previews | `.mock(reply: "...")` | none |

### Defining a tool

```swift
struct WeatherInput: Decodable, Sendable { let city: String }

let weatherTool = Tool(
    name: "get_weather",
    description: "Current weather for a city.",
    inputSchema: ["type": "object",
                  "properties": ["city": ["type": "string"]],
                  "required": ["city"]]
) { (input: WeatherInput) in
    "31°C and sunny in \(input.city)"
}
```

## How a request flows

```mermaid
sequenceDiagram
    participant App as Your app
    participant Client as LLMClient
    participant Provider as OpenAICompatibleProvider
    participant KC as Keychain
    participant Server as LLM server (e.g. Groq)

    App->>Client: stream(messages, tools)
    Client->>Provider: LLMRequest
    Provider->>KC: read API key
    Provider->>Server: POST /chat/completions (JSON, stream: true)
    loop server-sent events
        Server-->>Provider: data: {"choices":[{"delta":...}]}
        Note over Provider: SSEParser → OpenAIStreamDecoder
        Provider-->>Client: .text / .toolCall
        Client-->>App: .text("Hi")
    end
    Server-->>Provider: data: [DONE]
    Provider-->>Client: .done(usage, stopReason)
    alt stopReason == toolUse
        Client->>Client: run your Tool handler
        Client->>Provider: new LLMRequest + tool result
    else finished
        Client-->>App: .done(usage, stopReason)
    end
```

To watch every step live (request JSON, response headers, raw stream events, decoded events), run
`swift run QuickChat --trace` in `Examples/QuickChat`, or pass a `trace:` closure to any provider.
Secret headers are always redacted.

## Architecture

```
Sources/SwiftLLMKit/
  Core/        LLMClient, Message, Tool, StreamEvent, LLMError
  Providers/   LLMProvider protocol; Anthropic, OpenAI, Proxy, Mock
  Transport/   SSEParser, RetryPolicy
  Security/    KeychainKeyStore, PIIRedactor
```

## Security notes

- Never ship an API key inside an app binary: anything in the binary can be
  extracted. Use `ProxyProvider` in production.
- During development, keys live in the Keychain, not in source or `xcconfig`. `APIKey` has no
  string-literal case, so a key can't be hard-coded by accident.
- Errors never include the key, and the key is only sent in the `Authorization` header.

## Roadmap

- [x] SSE parser + tests
- [x] Streaming text
- [x] Tool calling loop
- [ ] Retries (typed errors done)
- [x] OpenAI-compatible + Mock providers
- [x] Keychain store
- [ ] Anthropic provider
- [ ] PII redactor (reversible)
- [ ] Proxy provider
- [ ] Demo app + GIF
- [ ] `v0.1.0`

## License

MIT. See [LICENSE](LICENSE).
