# Builds the check against the app's own PageStack.swift (or the file given) and runs it.
set -e
file="${1:-FlowMac/Views/PageStack.swift}"
out="$(mktemp -d)"
cp "$file" "$out/PageStack.swift"
xcrun swiftc -target "$(uname -m)-apple-macos26.0" scripts/pagestack-check/main.swift "$out/PageStack.swift" -o "$out/check"
"$out/check"
