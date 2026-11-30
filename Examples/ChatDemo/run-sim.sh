#!/bin/zsh
# Builds ChatDemo, installs it on a simulator and launches it with your Groq key, so you don't
# have to paste the key into the app.
#
# The key is read from your Mac's Keychain by the trusted `security` tool and passed only to
# this launch as GROQ_API_KEY (SIMCTL_CHILD_ variables reach the app's environment). It isn't
# written to the project, the scheme or the simulator. Debug builds read it; release builds don't.
#
# Usage: ./run-sim.sh ["iPhone 18 Pro"]

set -euo pipefail
cd "$(dirname "$0")"

DEVICE="${1:-iPhone 18 Pro}"
UDID="$(xcrun simctl list devices available | grep -F "$DEVICE (" | head -1 | grep -oE '[0-9A-F-]{36}')" || true
if [[ -z "$UDID" ]]; then
    echo "No available simulator named \"$DEVICE\". See: xcrun simctl list devices available" >&2
    exit 1
fi

xcrun simctl boot "$UDID" 2>/dev/null || true
open "$(xcode-select -p)/Applications/Simulator.app" 2>/dev/null || true   # show the window; not required

echo "Building for $DEVICE…"
xcodebuild -project ChatDemo.xcodeproj -scheme ChatDemo -destination "platform=iOS Simulator,id=$UDID" -quiet build

APP="$(xcodebuild -project ChatDemo.xcodeproj -scheme ChatDemo -destination "platform=iOS Simulator,id=$UDID" \
    -showBuildSettings 2>/dev/null | awk -F' = ' '/ CODESIGNING_FOLDER_PATH /{print $2; exit}')"
xcrun simctl install "$UDID" "$APP"
xcrun simctl terminate "$UDID" dev.swiftllmkit.ChatDemo 2>/dev/null || true

if key="$(security find-generic-password -s SwiftLLMKit -a groq -w 2>/dev/null)"; then
    SIMCTL_CHILD_GROQ_API_KEY="$key" xcrun simctl launch "$UDID" dev.swiftllmkit.ChatDemo >/dev/null
    echo "Launched with the Groq key from your Keychain."
else
    xcrun simctl launch "$UDID" dev.swiftllmkit.ChatDemo >/dev/null
    echo "Launched without a key. Add one in the app's Settings, or use the Mock provider."
fi
