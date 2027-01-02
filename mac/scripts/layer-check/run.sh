# Builds the check and runs it.
set -e
out="$(mktemp -d)"
xcrun swiftc -target "$(uname -m)-apple-macos26.0" scripts/layer-check/main.swift scripts/layer-check/stand-ins.swift FlowMac/App/PagePath.swift FlowMac/Views/DetailOverlay.swift FlowMac/Views/CoveredPage.swift FlowMac/Views/PageStack.swift FlowMac/Views/PageSearch.swift FlowMac/Views/Tooltip.swift -o "$out/check"
"$out/check"
