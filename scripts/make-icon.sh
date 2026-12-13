#!/bin/bash
# Makes every size of Ellie's app icon from one 1024px picture
# (scripts/icon/app-icon-1024.png, the blue elephant face on paper).
# Replace that picture, run this, rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
source=scripts/icon/app-icon-1024.png
out=Ellie/Assets.xcassets/AppIcon.appiconset
for size in 16 32 128 256 512; do
  sips -z $size $size "$source" --out "$out/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$source" --out "$out/icon_${size}x${size}@2x.png" >/dev/null
done
echo "App icon updated in $out"
