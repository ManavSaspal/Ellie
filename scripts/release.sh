#!/bin/bash
# Publishes a new version of Ellie on GitHub so friends can install or update.
# Run it:  ./scripts/release.sh
# It builds the zip (scripts/package.sh), pushes main, and creates a GitHub
# release with the zip attached as Ellie.zip, which is what get-ellie.sh downloads.
set -euo pipefail
cd "$(dirname "$0")/.."

GH="$(command -v gh || echo "$HOME/.local/bin/gh")"
[ -x "$GH" ] || { echo "Error: the gh tool isn't installed."; exit 1; }

if [ -n "$(git status --porcelain)" ]; then
    echo "Error: commit your changes first, so the release matches the code on GitHub."
    exit 1
fi

./scripts/package.sh
zip=$(ls -t build/share/Ellie-*.zip | head -1)
cp "$zip" build/share/Ellie.zip

version=$(defaults read "$PWD/build/Build/Products/Release/Ellie.app/Contents/Info.plist" CFBundleShortVersionString)
tag="v$version-$(date +%Y%m%d-%H%M)"

git push origin main
"$GH" release create "$tag" build/share/Ellie.zip \
    --title "Ellie $version ($(date '+%b %-d, %Y'))" \
    --notes "Install or update with one line in Terminal:

\`\`\`
curl -fsSL https://raw.githubusercontent.com/$("$GH" repo view --json nameWithOwner -q .nameWithOwner)/main/scripts/get-ellie.sh | bash
\`\`\`"

echo "Released $tag"
