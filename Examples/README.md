- `QuickChat`: terminal chat with streaming and one tool, using Groq.
  - `cd QuickChat && ./run.sh`: normal chat (reads the key without a Keychain pop-up)
  - `./run.sh --trace`: also shows the request JSON, response headers, raw stream
    events and decoded events for every round
- `ChatDemo`: a SwiftUI streaming chat (added in the demo milestone).
