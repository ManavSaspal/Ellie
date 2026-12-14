#!/bin/bash
# Installs (or updates) Ellie from the latest GitHub release.
#
#   curl -fsSL https://raw.githubusercontent.com/SaathvikaJali/Ellie/main/scripts/get-ellie.sh | bash
#
# What it does, in order:
#   1. Checks this Mac can run Ellie (Apple Silicon, macOS 26 or later).
#   2. Downloads the latest Ellie.zip from GitHub Releases.
#   3. Checks the app's signature, quits any running Ellie, and puts it in /Applications.
#   4. Opens Ellie, which then walks you through permissions.
# It never asks for your password and touches nothing outside /Applications/Ellie.app.
set -euo pipefail

REPO="${ELLIE_REPO:-SaathvikaJali/Ellie}"
URL="https://github.com/$REPO/releases/latest/download/Ellie.zip"
DEST="/Applications/Ellie.app"

say()  { printf '\033[1m%s\033[0m\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

# 1. Can this Mac run Ellie?
[ "$(uname -s)" = "Darwin" ] || fail "Ellie only runs on macOS."
[ "$(uname -m)" = "arm64" ]  || fail "Ellie needs an Apple Silicon Mac (M1 or newer)."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 26 ] || fail "Ellie needs macOS 26 or later. This Mac has $(sw_vers -productVersion)."

# 2. Download the latest release.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
say "Downloading Ellie…"
# Show a progress bar for people, stay quiet when Claude Code or another tool runs this.
if [ -t 2 ]; then progress=--progress-bar; else progress=-sS; fi
curl -fL $progress "$URL" -o "$tmp/Ellie.zip" || fail "Couldn't download $URL"
ditto -x -k "$tmp/Ellie.zip" "$tmp/unzipped"
app=$(find "$tmp/unzipped" -maxdepth 3 -name Ellie.app -type d | head -1)
[ -n "$app" ] || fail "The download didn't contain Ellie.app."

# 3. Check it, then install.
codesign --verify --deep --strict "$app" || fail "Ellie's signature didn't check out, so it wasn't installed."
if pgrep -x Ellie >/dev/null; then
    say "Quitting the running Ellie…"
    pkill -x Ellie || true
    sleep 1
fi
say "Installing to $DEST…"
rm -rf "$DEST"
ditto "$app" "$DEST"
# Clear the "downloaded from the internet" flag so macOS doesn't block the first launch.
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

# 4. Open it.
open "$DEST"
say "Ellie is installed and open. Look for the elephant face in your menu bar."

if ! command -v claude >/dev/null && [ ! -x "$HOME/.local/bin/claude" ] && [ ! -x /opt/homebrew/bin/claude ]; then
    echo
    say "One more thing: Claude Code isn't installed."
    echo "Ellie uses it for AI cleanup and meeting notes. Install it with:"
    echo "  curl -fsSL https://claude.ai/install.sh | bash"
    echo "then run 'claude' once to log in."
fi
