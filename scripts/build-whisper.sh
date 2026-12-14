#!/bin/bash
# Builds the Whisper speech engine Ellie uses for Hindi and mixed languages:
# two self-contained programs from whisper.cpp (static libraries, Metal GPU
# code built in), so people don't need Homebrew or anything else installed:
#   whisper-server  keeps the model loaded and transcribes over 127.0.0.1
#   whisper-cli     runs once per recording, the fallback if the server isn't up
#
#   ./scripts/build-whisper.sh                   builds both into Ellie/Resources/Whisper
#   ./scripts/build-whisper.sh <output folder>   builds them somewhere else
#
# Needs: git, cmake (brew install cmake) and the Xcode command line tools.
# The binaries aren't checked in (see .gitignore). Run this once before building
# Ellie; Xcode then copies them into the app like any other resource. Without
# them Ellie still works, and looks for a Homebrew whisper-cli instead.
#
# Signing: ad-hoc by default. For a build you'll notarize, pass your
# Developer ID:  WHISPER_SIGN_IDENTITY="Developer ID Application: ..." ./scripts/build-whisper.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="v1.9.6"   # the version Ellie's Hindi output was tested with
OUT_DIR="${1:-Ellie/Resources/Whisper}"
IDENTITY="${WHISPER_SIGN_IDENTITY:--}"

command -v cmake >/dev/null || { echo "cmake is needed: brew install cmake"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Getting whisper.cpp ${VERSION}…"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VERSION" https://github.com/ggml-org/whisper.cpp.git "$work/src"

echo "Building whisper-cli and whisper-server (a few minutes)…"
# Static libraries so it's one file. Metal on, with its GPU code built into
# the binary. GGML_NATIVE off so it runs on every Apple Silicon Mac, not just
# this one. No SDL (mic input) or curl: Ellie hands it the audio itself.
cmake -S "$work/src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
    -DGGML_NATIVE=OFF -DGGML_BLAS=ON \
    -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=ON -DWHISPER_BUILD_EXAMPLES=ON \
    > "$work/configure.log" || { cat "$work/configure.log"; exit 1; }
cmake --build "$work/build" --config Release --target whisper-cli whisper-server -j "$(sysctl -n hw.ncpu)" \
    > "$work/build.log" || { tail -40 "$work/build.log"; exit 1; }

mkdir -p "$OUT_DIR"
for name in whisper-cli whisper-server; do
    out="$OUT_DIR/$name"
    cp "$work/build/bin/$name" "$out"
    strip -x "$out"

    # It must only depend on macOS itself, never on Homebrew.
    if otool -L "$out" | tail -n +2 | grep -v -E '^\s+(/usr/lib/|/System/Library/)'; then
        echo "$name links to something outside macOS (above). Not self-contained."
        exit 1
    fi

    # Hardened runtime, so a notarized Ellie can carry it.
    codesign --force --sign "$IDENTITY" --options runtime "$out"
    echo "Built: $out ($(du -h "$out" | cut -f1))"
done
cp "$work/src/LICENSE" "$OUT_DIR/whisper.cpp-LICENSE.txt"
