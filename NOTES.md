# Notes

Decisions, bugs and measurements, written as I build. Source material for blog
posts and interview stories.

## 2026-11-25: Package setup

- **Swift tools 6.0, Swift 6 language mode.** Strict concurrency is on by
  default in Swift 6 mode, so `Sendable` problems show up from day one.
- **Minimum platforms iOS 16 / macOS 13.** `URLSession.bytes(for:)` needs
  iOS 15; iOS 16 adds `Task.sleep(for:)` and `Duration`, which keep
  `RetryPolicy` clean. Low enough that most apps can adopt the package.
- **Swift Testing** (`@Test`, `#expect`) instead of XCTest.
- **SSE fixtures** live in `Tests/SwiftLLMKitTests/Fixtures` as a copied
  resource, loaded with `Bundle.module`.
- **Toolchain gotcha:** a `swiftly` install put Swift 5.0.3 ahead of Xcode's
  toolchain on `PATH`, so a bare `swift build` used the wrong compiler. Fix:
  `swiftly use xcode`, or run `xcrun swift ...`.

## 2026-11-30: Public API and LLMClient

- **The client runs the tool loop, not the app.** A `Tool` carries its handler, so
  `LLMClient` can run it, send the `tool_result` back and keep streaming. The app
  just watches `.toolCall` / `.toolResult` events. Tool errors go back to the model
  as `isError: true` results instead of crashing the stream, so the model can recover.
- **Providers handle one request; the client handles the conversation.** A provider
  only turns one HTTP response into `.text` / `.toolCall` / `.done`. Retries, tool
  rounds and (later) PII redaction live in the client, so every provider gets them.
- **`.mock(...)` / `.anthropic(...)` leading-dot syntax** comes from
  `extension LLMProvider where Self == MockProvider` (SE-0299). It needs a *generic*
  `init<P: LLMProvider>(provider: P)`; it doesn't work with an `any LLMProvider` parameter.
- **No string-literal API key.** `APIKey` is `.keychain`, `.environment` or `.store`, so
  there's no easy way to hard-code a key by accident.
- **Keychain:** `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (never backed up or
  synced). Save uses `SecItemUpdate`, falling back to `SecItemAdd` on `errSecItemNotFound`.
- **Cancellation:** `AsyncThrowingStream.onTermination` cancels the inner `Task`, so
  breaking out of `for try await` stops the provider. Tested with a slow mock.
- Swift 6 gotcha: a generic closure capturing `Input.Type` warns about non-Sendable
  metatypes; constraining `Input: Decodable & Sendable` fixes it.

## 2026-11-30: OpenAI-compatible provider, first live call (Groq)

- **One provider, many servers.** OpenAI, Groq, Gemini, Ollama and OpenRouter all speak
  Chat Completions, so `OpenAICompatibleProvider` takes an endpoint (base URL + quirks)
  instead of having a class per vendor. Only Groq is verified live so far.
- **Free model:** Groq's free tier (no card) serves `openai/gpt-oss-20b` and `-120b`,
  OpenAI's open-weight models. xAI's console (Grok, not Groq) needs billing first.
- **Measured:** 0.34 s for a short answer, 0.87 s for a full tool loop (2 round trips).
- **Gotcha: reasoning tokens.** gpt-oss streams hidden `delta.reasoning` before the
  answer. With `max_completion_tokens: 200`, 185 went on reasoning and the answer was
  cut off (`finish_reason: length`). Reasoning is ignored in the output but still counts
  toward the token limit, so keep `maxTokens` generous (default 1024).
- **Gotcha: usage is sent twice** (on the finish chunk and again in a final chunk with no
  choices). Keep the last value; don't add them up.
- **Gotcha: `URLSession.AsyncBytes.lines` drops empty lines**, and in SSE empty lines are
  what end an event. So `SSEParser` works on raw bytes.
- **Tool-call arguments stream as string fragments**, keyed by `index`. Collect them and
  parse once with `JSONDecoder` at the end. Never pattern-match partial JSON.
- **Keychain prompt:** the first live run took ~32 s. A key saved by the `security` CLI
  belongs to that tool's access list, so macOS asked before letting the test binary read it.
- **Fixtures** are real recorded Groq streams (text, length cut-off, tool call), checked
  for keys before committing (`grep gsk_` is clean).
- **Live tests are opt-in** (`SWIFTLLMKIT_LIVE_TESTS=1`), so CI never calls the network.

## 2026-11-30: Tracing the wire

- **`trace:` hook on providers** (`ProviderTraceEvent`): request → response headers → raw SSE
  event → decoded `StreamEvent`. Called in order on the provider's task. It's a closure, not
  logging, so nothing is printed or stored unless the app asks.
- **Redaction:** `Authorization`, `x-api-key`, cookies, `*token` and `*secret*` headers become
  `[REDACTED]`. My first rule (`contains("token")`) also hid `x-ratelimit-remaining-tokens`,
  which is just a count. Caught by eye in the trace output; now covered by a test.
- **The request body isn't redacted** because it's the user's prompt. That's exactly what the
  PII redactor will deal with later. Never ship tracing turned on.
- **Groq free-tier limits** (from response headers): 1,000 requests/day and 8,000 tokens/minute
  for gpt-oss-20b. Reasoning tokens count, so one "hi" uses about 150–300 tokens.
- **Ordering trick in QuickChat --trace:** print everything from the trace callback and the tool
  handler (both run in order inside the client's loop). The main loop only prints the final
  answer at `.done`. Printing deltas from the main loop too would interleave with the trace.
- **What a tool loop costs:** "weather in Pune" = 2 requests, 295 input + 85 output tokens. The
  second request re-sends the whole conversation plus the tool result. Models are stateless.

## 2026-11-30: The Keychain pop-up

- **Symptom:** every QuickChat run showed "QuickChat wants to use your confidential information
  stored in SwiftLLMKit in your keychain", even after clicking Always Allow.
- **Cause:** macOS Keychain items carry an access list of trusted apps. The item was created by
  `/usr/bin/security`, so only `security` is trusted. "Always Allow" adds the *current code
  signature* of QuickChat, but `swift build` ad-hoc-signs a new binary each time, so macOS sees a
  new app after every rebuild.
- **Rejected fixes:** `security add-generic-password -A` (any app can read the key, which defeats
  the point); `-T <path>` (the signature still changes per build); a `.env` file (a plaintext key
  on disk, one `git add -A` away from being committed).
- **Fix:** `security find-generic-password -w` (trusted, no prompt) → `GROQ_API_KEY` for that one
  process (`run.sh`), plus `APIKey.firstAvailable([.environment, .keychain])` so the Keychain
  isn't touched when the environment variable is set.
- **Not an issue on iOS:** each app has its own Keychain access group and reads its own items
  silently. The prompt only happens with macOS file-based Keychain items and unsigned tools.

## 2026-11-30: ChatDemo (SwiftUI) and what it caught

- **Project file written by hand** (no XcodeGen): `objectVersion = 77` with a
  `PBXFileSystemSynchronizedRootGroup`, so new Swift files are picked up without editing the
  project, plus `XCLocalSwiftPackageReference "../.."` for the package. Built clean first try.
- **Bug found: a silent empty answer.** "Write a 400 word story" showed nothing. The logs showed
  HTTP 200 and 305 KB streamed: the reasoning model spent all 1,024 tokens (the client default)
  thinking and stopped with `maxTokens` before writing a word. Fixes: the app shows a notice for
  `maxTokens` and for answers with no text, and ChatDemo uses `maxTokens: 4096`. The same story
  then took 2,957 output tokens. **Open question for the package:** should the default be higher,
  or should `LLMClient` warn when a `maxTokens` stop comes with no text?
- **"Thinking…" state:** reasoning takes 1–2 s with no text. The view model exposes
  `isThinking` (streaming, but no assistant text yet).
- **Cancellation verified in the network logs:** tapping Stop during a request → CFNetwork
  `-999 cancelled` after 21 ms with 0 response bytes. The request is really closed.
- **Multi-turn:** the second request's body was 3 KB because it carries the whole first story. The
  model has no memory; every request re-sends the history. Long chats get expensive.
- **SwiftUI gotcha:** after Clear, the `ScrollView` kept the old content offset, so new messages
  were drawn off-screen. Fixed by giving the scroll view an `.id(conversationID)` that changes on
  Clear.
- **Key in the simulator without typing it:** `SIMCTL_CHILD_GROQ_API_KEY=… xcrun simctl launch`
  passes environment variables to the app. Debug builds read `GROQ_API_KEY` first
  (`APIKey.firstAvailable`); release builds only read the Keychain.
- **Xcode custom build location** on this machine (`Build/Products` next to the project) put
  build output inside `Examples/`, so `.gitignore` now has `Examples/**/Build/`.

## 2026-11-30: Debugging on a device

- **Signing without committing a team ID:** `ChatDemo.xcconfig` (committed) sets the defaults and
  does `#include? "Local.xcconfig"`. The `?` makes the include optional, so a fresh clone still
  builds for the simulator. `Local.xcconfig` holds `DEVELOPMENT_TEAM` and `BUNDLE_ID_PREFIX` and
  is gitignored by the existing `*.xcconfig` rule.
- **Gotcha:** target-level build settings beat the xcconfig, so `PRODUCT_BUNDLE_IDENTIFIER` and
  `CODE_SIGN_STYLE` had to be removed from the target for the xcconfig to take effect.
- **Console trace in the app:** the same `trace:` hook as QuickChat, printed with `print` (shows in
  Xcode's console; no ANSI colours, since Xcode doesn't render them). Debug builds only, with a
  toggle in Settings.
- **Device checks before the first run:** `xcrun devicectl list devices` showed the phone as
  "connected (no DDI)", and `xcodebuild` reported "Developer Mode disabled". Developer Mode is a
  setting on the phone itself; nothing on the Mac can turn it on.
- **Don't sign side projects with an employer's team:** automatic signing registers the bundle ID
  and device in that team's account.
