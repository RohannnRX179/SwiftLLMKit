# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Package skeleton, CI workflow, and repo template files.
- Public API: `LLMClient` (streaming + automatic tool loop), `Message`, `Tool`,
  `ToolCall`, `ToolResult`, `StreamEvent`, `Usage`, `StopReason`, `Completion`,
  `JSONValue`, typed `LLMError`.
- `LLMProvider` protocol and `MockProvider`.
- `APIKey` sources (Keychain, environment, custom store), `KeychainKeyStore`,
  `InMemoryKeyStore`.
- `OpenAICompatibleProvider` for OpenAI, Groq, Gemini, Ollama and other compatible
  servers: SSE streaming, tool-call argument assembly, typed HTTP errors.
- `SSEParser` (byte-level, WHATWG event-stream format).
- Recorded Groq stream fixtures, `URLProtocol` HTTP mocks, opt-in live tests.
- `Examples/QuickChat`: a terminal chat with streaming and one tool.
- `ProviderTraceEvent` / `trace:` hook: see the request, response headers, raw SSE events
  and decoded events. Secret headers are redacted. `QuickChat --trace` prints them in colour.
- `APIKey.firstAvailable([...])`: try several key sources in order (e.g. environment
  variable, then Keychain). `Examples/QuickChat/run.sh` runs the demo without a Keychain prompt.
- `Examples/ChatDemo`: SwiftUI iPhone app (streaming, tool calls, Stop, "Thinking…" state,
  friendly errors, Keychain key storage, offline mock mode) using the local package.
- ChatDemo: debug-only console trace of requests and responses, device signing through a
  gitignored `Local.xcconfig`, and `DEBUGGING.md` (line-by-line request flow, breakpoints).
