# SwiftLLMKit

[![CI](https://github.com/RohannnRX179/SwiftLLMKit/actions/workflows/ci.yml/badge.svg)](https://github.com/RohannnRX179/SwiftLLMKit/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![Platforms](https://img.shields.io/badge/platforms-iOS%2016%20%7C%20macOS%2013-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

A Swift package that lets iOS and macOS apps talk to LLMs **safely**: streaming
responses, tool calling, retries, and security by default.

> 🚧 Work in progress. The API below is the target for `v0.1.0`.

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

## Usage (target API)

```swift
let client = LLMClient(
    provider: .anthropic(key: .keychain("anthropic")),
    model: "claude-opus-5-5",
    redactor: .default
)

for try await event in client.stream(messages: [.user("What did I spend on food?")],
                                     tools: [spendingTool]) {
    switch event {
    case .text(let delta):    print(delta, terminator: "")
    case .toolCall(let call): let result = try await run(call)
    case .done(let usage, let stop): print("\n\(usage.outputTokens) tokens, stop: \(stop)")
    }
}
```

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
- During development, keys live in the Keychain, not in source or `xcconfig`.

## Roadmap

- [ ] SSE parser + tests
- [ ] Streaming text
- [ ] Tool calling loop
- [ ] Retries + typed errors
- [ ] OpenAI + Mock providers
- [ ] Keychain store
- [ ] PII redactor (reversible)
- [ ] Proxy provider
- [ ] Demo app + GIF
- [ ] `v0.1.0`

## License

MIT. See [LICENSE](LICENSE).
