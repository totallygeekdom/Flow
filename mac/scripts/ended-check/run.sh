# Builds the check and runs it.
set -e
out="$(mktemp -d)"
xcrun swiftc -target "$(uname -m)-apple-macos26.0" scripts/ended-check/main.swift FlowMac/Player/FrameGrab.swift -o "$out/check"
"$out/check"
