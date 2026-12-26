#!/bin/sh
# Installs the built app as ~/Applications/Flow Mac.app without ever leaving a half-copied
# app in place (launching during the old "delete, then copy" window crashed the sandbox
# setup with "code signature is not valid").
#
# 1. copy the build next to the destination (same volume) under a temporary name
# 2. check its signature; stop, leaving the installed app alone, if it's invalid
# 3. swap it into place with two quick renames
# It never quits a running Flow Mac: the running copy keeps working, and the new one is
# used the next time the app is opened.
set -eu

SRC="${1:?usage: install.sh path/to/Flow.app}"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Flow Mac.app"
STAGE="$DEST_DIR/.Flow Mac.app.new"
OLD="$DEST_DIR/.Flow Mac.app.old.$$"
running() { pgrep -f "Flow Mac.app.*/Contents/MacOS/" >/dev/null 2>&1; }

mkdir -p "$DEST_DIR"
rm -rf "$STAGE"
# Old copies are only removed once nothing is running from them.
running || rm -rf "$DEST_DIR"/.Flow\ Mac.app.old*
ditto "$SRC" "$STAGE"

if ! codesign --verify --deep --strict "$STAGE" 2>/tmp/flow-codesign.err; then
    echo "The built app's signature is not valid, so the installed app was left alone:" >&2
    cat /tmp/flow-codesign.err >&2
    rm -rf "$STAGE"
    exit 1
fi

[ -e "$DEST" ] && mv "$DEST" "$OLD"
mv "$STAGE" "$DEST"
# A running app still reads files from its own bundle, so leave that copy for next time.
running || rm -rf "$OLD"
mdimport "$DEST" || true

echo "Installed $DEST"
if running; then
    echo "Flow Mac is running the previous build. Quit it (⌘Q) and open it again to use this one."
else
    echo "Flow Mac is not running; it's safe to open now."
fi
