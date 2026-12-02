# Debugging ChatDemo and SwiftLLMKit

How a request flows through the code, where to put breakpoints, and how to run on a real iPhone.
Line numbers are as of commit time; if they drift, search for the code shown.

## 1. Run on your iPhone

1. **On the phone:** Settings → Privacy & Security → **Developer Mode** → on. It restarts and asks
   you to confirm. Connect it by cable and tap **Trust** if asked.
2. **Signing:** copy `Local.example.xcconfig` to `Local.xcconfig` (gitignored) and fill in:
   ```
   DEVELOPMENT_TEAM = ABCDE12345     // Xcode → Settings → Accounts → your team
   BUNDLE_ID_PREFIX = com.yourname   // anything unique to your team
   ```
   Use your **own** Apple ID team (a free Personal Team works; its apps expire after 7 days) or
   your own paid developer account, not an employer's team.
3. Open `ChatDemo.xcodeproj`, pick your iPhone in the device menu, press **⌘R**.
4. **API key on the device:** in the app, Settings → paste your Groq key → **Save to Keychain**.
   It's stored in that phone's Keychain and survives reinstalls from Xcode. (`run-sim.sh` only
   works for simulators.)
5. **See the traffic:** Settings → Debugging → **Print traffic to Xcode console** (on by default
   in debug builds). Open Xcode's console with **⇧⌘C**. Each request prints:
   ```
   ━━━━━━━━ SwiftLLMKit ▶ REQUEST (round 1) ━━━━━━━━
   POST https://api.groq.com/openai/v1/chat/completions
   Authorization: [REDACTED]
   { …pretty JSON body… }
   ━━━━━━━━ ◀ RESPONSE HTTP 200 ━━━━━━━━
   x-ratelimit-remaining-requests: 999
   ◀ #2 delta: {"reasoning":"The"}   (model thinking)
      … 23 more reasoning chunks (ignored by the decoder)
   ◀ #26 delta: {"tool_calls":[…"get_weather"…]}
      → .toolCall(ToolCall(… name: "get_weather", arguments: {"city":"Pune"}))
   ```

## 2. What runs when you tap Send

`A` = app (`Examples/ChatDemo/ChatDemo/`), `K` = package (`Sources/SwiftLLMKit/`).

| # | File:line | Code | What happens |
|---|---|---|---|
| 1 | A `ChatView.swift:114` | `Button("Send") { model.send() }` | You tap Send |
| 2 | A `ChatViewModel.swift:44` | `func send(_:)` | Adds your bubble, appends `.user(text)` to `history` |
| 3 | A `ChatViewModel.swift:52` | `settings.makeClient(for:)` | → A `AppSettings.swift:104` builds `LLMClient(provider: .groq(key:trace:), maxTokens: 4096)` |
| 4 | A `ChatViewModel.swift:78` | `client.stream(messages:tools:system:)` | Returns an `AsyncThrowingStream`; nothing is sent yet |
| 5 | A `ChatViewModel.swift:80` | `for try await event in events` | Starts iterating, which starts the work below |
| 6 | K `Core/LLMClient.swift:57` | `try await runLoop(...)` | The agent loop starts (runs on a background task) |
| 7 | K `Core/LLMClient.swift:108` | `let request = LLMRequest(...)` | Your messages, tools, model and token limit become one `LLMRequest` |
| 8 | K `Core/LLMClient.swift:120` | `provider.stream(request)` | Hands it to the provider |
| 9 | K `Providers/OpenAICompatibleProvider.swift:93` | `makeURLRequest(for:)` | Builds the HTTP request ↓ |
| 10 | K `…Provider.swift:147` | `key.resolve()` | Reads the API key (→ K `Security/APIKey.swift:27`: env var, then Keychain) |
| 11 | K `…Provider.swift:149` | `urlRequest.httpBody = …` | **The JSON body is created here** (Swift types → OpenAI JSON) |
| 12 | K `…Provider.swift:101` | `session.bytes(for: urlRequest)` | **The network call.** Waits for HTTP status + headers |
| 13 | K `…Provider.swift:108` | `guard (200..<300)…` | Not 2xx → body read → K `Transport/HTTPErrorMapper.swift:5` → typed `LLMError` |
| 14 | K `…Provider.swift:125` | `parser.push(byte)` | Bytes → K `Transport/SSEParser.swift:36` → one `data:` event per blank line |
| 15 | K `…Provider.swift:127` | `decoder.handle(event)` | **Raw event → JSON chunk** (K `…Provider.swift:303`) |
| 16 | K `…Provider.swift:328` | `events.append(.text(content))` | **A piece of answer text becomes `.text`** (reasoning is skipped) |
| 17 | K `Core/LLMClient.swift:124` | `emit(.text(delta))` | Passed up to your stream |
| 18 | A `ChatViewModel.swift:82` | `case .text(let delta)` | Appended to the bubble → SwiftUI redraws |
| 19 | K `…Provider.swift:350` | `decoder.finish()` | Stream ended: tool-call JSON parsed (line 365), then `.done` |
| 20 | K `Core/LLMClient.swift:143` | `emit(.done(...))` | No tool call → finished → A `ChatViewModel.swift:106` writes the footer |

**If the model calls a tool** (e.g. "weather in Pune"), after step 19:

| # | File:line | What happens |
|---|---|---|
| T1 | K `Core/LLMClient.swift:156` | `run(call, with:)` looks up the tool by name |
| T2 | A `DemoTools.swift:21` | **Your tool code runs** (`get_weather`) |
| T3 | K `Core/LLMClient.swift:161` | The result is appended as a `tool` message |
| T4 | → step 7 again | Round 2: the whole conversation plus the tool result is sent again |

**If anything fails**, the error arrives at A `ChatViewModel.swift:130` (`catch`) and becomes a
message via `friendlyMessage(for:)`.

## 3. Breakpoints that print without stopping

Package files can take breakpoints like app files: open them with **⌘⇧O** (e.g. type
`OpenAICompatibleProvider`). Click the line number, then right-click the breakpoint → **Edit
Breakpoint** → **Add Action → Debugger Command**, and tick **Automatically continue after
evaluating actions**, so it prints and keeps going.

| Where | Debugger command | Prints |
|---|---|---|
| `…Provider.swift:150` (`return urlRequest`) | `po String(decoding: urlRequest.httpBody!, as: UTF8.self)` | The exact JSON being sent |
| `…Provider.swift:108` | `po http.statusCode` | HTTP status |
| `…Provider.swift:127` | `po event.data` | Every raw stream event (there are hundreds; use a condition, below) |
| `…Provider.swift:328` | `po content` | Each piece of answer text |
| `Core/LLMClient.swift:156` | `po call` | The tool call the model asked for |
| A `ChatViewModel.swift:130` | `po error` | The full error before it's made friendly |

Tips:
- **Condition** to skip reasoning chunks at line 127: `!event.data.contains("\"reasoning\"")`.
- To actually pause and look around, leave "Automatically continue" off. While paused, the
  request may time out if you wait a long time; that's expected.
- **Don't** `po urlRequest.allHTTPHeaderFields` or `po key`: that prints your API key into the
  Xcode console and its logs. The console trace redacts it for you.
- Debug builds are unoptimised (`-Onone`), so all local variables are visible.
