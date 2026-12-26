# Builds the check and runs it.
set -e
out="$(mktemp -d)"
xcrun swiftc -target "$(uname -m)-apple-macos26.0" scripts/layer-check/main.swift FlowMac/Views/DetailOverlay.swift FlowMac/App/TitleBarCover.swift -o "$out/check"
"$out/check"
