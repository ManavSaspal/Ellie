#!/bin/bash
# Builds a Release copy of Ellie and zips it up to send to a friend.
# Run it:  ./scripts/package.sh
# The zip lands in build/share/, with the install guide inside.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "Building Ellie (Release)…"
./scripts/ensure-whisper.sh   # Hinglish's speech engine, built once
xcodebuild -project Ellie.xcodeproj -scheme Ellie -configuration Release \
    -derivedDataPath build -allowProvisioningUpdates build \
    | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

app="build/Build/Products/Release/Ellie.app"
version=$(defaults read "$PWD/$app/Contents/Info.plist" CFBundleShortVersionString)
stamp=$(date +%Y-%m-%d)
name="Ellie-$version-$stamp"

# Stage the app and the guide in a temporary folder outside Documents.
# Documents syncs with iCloud, which tags files with hidden Finder info,
# and macOS treats an app carrying that info as having a broken signature.
tmp=$(mktemp -d)
stage="$tmp/$name"
mkdir -p "$stage" build/share
ditto --norsrc --noextattr "$app" "$stage/Ellie.app"
cp INSTALL.md "$stage/How to install Ellie.txt"
xattr -cr "$stage"

# Stop here if the signature isn't clean, so we never send a broken copy.
codesign --verify --deep --strict "$stage/Ellie.app"

# ditto keeps the code signature intact (a plain zip can break it).
rm -f "build/share/$name.zip"
ditto -c -k --norsrc --noextattr --keepParent "$stage" "build/share/$name.zip"
rm -rf "$tmp"

echo "Done: build/share/$name.zip"
open -R "build/share/$name.zip"
