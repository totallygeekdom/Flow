# Builds the check and runs it.
set -e
out="$(mktemp -d)"
xcrun swiftc -target "$(uname -m)-apple-macos26.0" scripts/tabs-check/main.swift FlowMac/App/AppTabs.swift -o "$out/check"
"$out/check"
