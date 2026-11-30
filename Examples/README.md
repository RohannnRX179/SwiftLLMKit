- `QuickChat`: terminal chat with streaming and one tool, using Groq.
  - `cd QuickChat && ./run.sh`: normal chat (reads the key without a Keychain pop-up)
  - `./run.sh --trace`: also shows the request JSON, response headers, raw stream
    events and decoded events for every round
- `ChatDemo`: SwiftUI iPhone app with streaming, a tool call, Stop/cancellation and Keychain key storage.
  Open `ChatDemo/ChatDemo.xcodeproj` and press ⌘R, or run `ChatDemo/run-sim.sh`.
