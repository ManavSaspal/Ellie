#!/bin/bash
# Makes sure the Whisper helpers Hinglish needs are there before Ellie is built.
# They aren't checked in (see .gitignore), so the first build on a Mac makes them.
# install.sh and package.sh run this for you.
set -euo pipefail
cd "$(dirname "$0")/.."

dir="Ellie/Resources/Whisper"
if [ -x "$dir/whisper-server" ] && [ -x "$dir/whisper-cli" ]; then
    exit 0
fi
if ! command -v cmake >/dev/null; then
    echo "Note: cmake isn't installed (brew install cmake), so this build won't include Hinglish."
    echo "      Everything else works as usual."
    exit 0
fi
./scripts/build-whisper.sh
