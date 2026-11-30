#!/bin/zsh
# Runs QuickChat with the Groq key from the Keychain, without a Keychain pop-up.
#
# The key was saved by the `security` tool, so `security` may read it without asking.
# We pass it to QuickChat in GROQ_API_KEY for this one process only: it isn't exported to
# your shell, written to a file, or shown on screen.
#
# Usage: ./run.sh            normal chat
#        ./run.sh --trace    show request, headers, raw stream and decoded events

set -euo pipefail
cd "$(dirname "$0")"

if ! key="$(security find-generic-password -s SwiftLLMKit -a groq -w 2>/dev/null)"; then
    echo "No Groq key in the Keychain. Save one with:" >&2
    echo "  security add-generic-password -U -s SwiftLLMKit -a groq -w" >&2
    exit 1
fi

GROQ_API_KEY="$key" exec xcrun swift run QuickChat "$@"
