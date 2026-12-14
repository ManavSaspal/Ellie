#!/bin/bash
# Builds a Release copy of Ellie and installs it in /Applications.
# Run it again whenever Ellie changes:  ./scripts/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/ensure-whisper.sh   # Hinglish's speech engine, built once

echo "Building Ellie (Release)…"
xcodebuild -project Ellie.xcodeproj -scheme Ellie -configuration Release \
    -derivedDataPath build -allowProvisioningUpdates build \
    | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

echo "Installing to /Applications…"
pkill -x Ellie || true          # quit any running Ellie (including one started from Xcode)
sleep 1
rm -rf /Applications/Ellie.app
ditto build/Build/Products/Release/Ellie.app /Applications/Ellie.app

open /Applications/Ellie.app
echo "Done. Ellie is running from /Applications."
