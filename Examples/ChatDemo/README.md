# ChatDemo

A SwiftUI iPhone app that shows SwiftLLMKit in a real UI: live streaming, a tool call, a Stop
button that cancels the network request, typed errors shown as friendly messages, and an API key
stored in the iOS Keychain.

It uses the package from this repo (`../..`), so changes to SwiftLLMKit show up on the next build.

## Run it

**From Xcode:** open `ChatDemo.xcodeproj`, pick an iPhone simulator, press ⌘R. Then either:
- open **Settings → paste your Groq key → Save to Keychain** (once per simulator), or
- switch the provider to **Mock (offline)** to try it without a key.

**On your iPhone:** turn on Developer Mode, put your team in `Local.xcconfig`
(copy `Local.example.xcconfig`), then ⌘R. Full steps, the line-by-line request flow and
breakpoint recipes are in [DEBUGGING.md](DEBUGGING.md).

**From the terminal** (simulator; passes the key from your Mac's Keychain, no pasting):
```bash
./run-sim.sh                    # default: iPhone 18 Pro
./run-sim.sh "iPhone 17 Pro"
```

## What to try

| Try | What it shows |
|---|---|
| "What's the weather in Pune?" | A tool call: the model asks for `get_weather`, the app runs it, the answer uses the result |
| A long request, then tap ■ | Cancellation: the HTTP request is closed, not just hidden |
| "Write a 400 word story" | Streaming plus the "Thinking…" state while the reasoning model thinks first |
| Delete the key, then send | `LLMError.missingAPIKey` turned into an actionable message |
| Settings → Mock | Fully offline, scripted answers (also used by SwiftUI previews) |

## Files

| File | What it does |
|---|---|
| `ChatViewModel.swift` | Turns `StreamEvent`s into chat rows; Stop; maps `LLMError` to messages |
| `ChatView.swift` | Chat list, input bar, Markdown rendering, tool-call chips |
| `SettingsView.swift` | Provider, model, and saving or deleting the key in the Keychain |
| `AppSettings.swift` | Builds the `LLMClient`; where the key comes from |
| `DemoTools.swift` | The fake `get_weather` tool and the offline mock provider |
| `ConsoleTrace.swift` | Debug builds: prints each request, raw stream and decoded event to the Xcode console |

## Security notes

- The key lives only in the Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). It's never
  shown after saving and never logged.
- Debug builds also accept `GROQ_API_KEY` from the launch environment (for `run-sim.sh`). Release
  builds only read the Keychain. **Never** put the key in the scheme's environment variables:
  shared schemes are committed to git.
- A production app shouldn't hold an LLM key at all. Use a proxy (planned `ProxyProvider`).
