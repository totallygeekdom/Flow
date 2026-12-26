# Builds the check optimised, as the Release app is, and runs it.
# `sh scripts/panel-check/run.sh old` builds the window without `dynamic`: that one should crash.
set -e
out="$(mktemp -d)"
source=FlowMac/Player/MiniPlayerPanel.swift
if [ "$1" = old ]; then
    sed 's/@objc dynamic override/override/' "$source" > "$out/MiniPlayerPanel.swift"
    source="$out/MiniPlayerPanel.swift"
fi
xcrun swiftc -O -wmo -target "$(uname -m)-apple-macos26.0" scripts/panel-check/main.swift "$source" -o "$out/check"
"$out/check"
