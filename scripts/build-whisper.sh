#!/bin/bash
# Builds the Whisper speech engine Ellie uses for Hindi and mixed languages:
# one self-contained `whisper-cli` (whisper.cpp, static libraries, Metal GPU
# code built in), so people don't need Homebrew or anything else installed.
#
#   ./scripts/build-whisper.sh                 builds Ellie/Resources/Whisper/whisper-cli
#   ./scripts/build-whisper.sh <output file>   builds it somewhere else
#
# Needs: git, cmake (brew install cmake) and the Xcode command line tools.
# The binary isn't checked in (see .gitignore). Run this once before building
# Ellie; Xcode then copies it into the app like any other resource. Without it
# Ellie still works, and looks for a Homebrew whisper-cli instead.
#
# Signing: ad-hoc by default. For a build you'll notarize, pass your
# Developer ID:  WHISPER_SIGN_IDENTITY="Developer ID Application: ..." ./scripts/build-whisper.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="v1.9.6"   # the version Ellie's Hindi output was tested with
OUT="${1:-Ellie/Resources/Whisper/whisper-cli}"
IDENTITY="${WHISPER_SIGN_IDENTITY:--}"

command -v cmake >/dev/null || { echo "cmake is needed: brew install cmake"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Getting whisper.cpp $VERSION…"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VERSION" https://github.com/ggml-org/whisper.cpp.git "$work/src"

echo "Building whisper-cli (a few minutes)…"
# Static libraries so it's one file. Metal on, with its GPU code built into
# the binary. GGML_NATIVE off so it runs on every Apple Silicon Mac, not just
# this one. No SDL (mic input), curl or server: Ellie only hands it a file.
cmake -S "$work/src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
    -DGGML_NATIVE=OFF -DGGML_BLAS=ON \
    -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_BUILD_EXAMPLES=ON \
    > "$work/configure.log" || { cat "$work/configure.log"; exit 1; }
cmake --build "$work/build" --config Release --target whisper-cli -j "$(sysctl -n hw.ncpu)" \
    > "$work/build.log" || { tail -40 "$work/build.log"; exit 1; }

mkdir -p "$(dirname "$OUT")"
cp "$work/build/bin/whisper-cli" "$OUT"
strip -x "$OUT"

# It must only depend on macOS itself, never on Homebrew.
if otool -L "$OUT" | tail -n +2 | grep -v -E '^\s+(/usr/lib/|/System/Library/)'; then
    echo "whisper-cli links to something outside macOS (above). Not self-contained."
    exit 1
fi

# Hardened runtime, so a notarized Ellie can carry it.
codesign --force --sign "$IDENTITY" --options runtime "$OUT"
cp "$work/src/LICENSE" "$(dirname "$OUT")/whisper.cpp-LICENSE.txt"
echo "Built: $OUT ($(du -h "$OUT" | cut -f1))"
