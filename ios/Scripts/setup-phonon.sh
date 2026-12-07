#!/usr/bin/env bash
# Sets up the on-device Phonon voice. Run once, then build the app in Xcode as usual.
#
# Puts into ios/PhononRuntime/, which is bundled into the app (about 100 MB):
#  - Gradium's Phonon 31m (Apache 2.0) as a Core ML bundle, from the xn-ptts
#    release that matches the Swift package in the project, with its English voices;
#  - every voice file in ios/PhononVoices/ (<name>.safetensors, from Gradium
#    Studio's "Download for Phonon"). Those may copy real people's voices, so
#    ios/PhononVoices/ stays on this Mac, out of git.
# The Phonon library itself comes through Swift Package Manager.
set -euo pipefail

IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$IOS_DIR/PhononRuntime"
WORK="$IOS_DIR/build/phonon"
VERSION=0.8.1
URL="https://github.com/gradium-ai/xn-ptts/releases/download/v$VERSION/phonon-31m-en-coreml.zip"
SHA256=843f9b39bed2068861777b121f12b9a233c2595d0175317ed2f12c55ea78217f

mkdir -p "$WORK"
if [ ! -d "$WORK/phonon-31m-en" ]; then
  echo "Downloading Phonon 31m (about 95 MB)…"
  curl -fL --progress-bar -o "$WORK/phonon.zip" "$URL"
  echo "$SHA256  $WORK/phonon.zip" | shasum -a 256 -c -
  unzip -q -o "$WORK/phonon.zip" -d "$WORK"
fi

mkdir -p "$OUT"
find "$OUT" -mindepth 1 ! -name README.md -exec rm -rf {} +
cp -R "$WORK/phonon-31m-en/." "$OUT/"

shopt -s nullglob
own=0
for v in "$IOS_DIR"/PhononVoices/*.safetensors; do cp "$v" "$OUT/voices/"; own=$((own + 1)); done
uv run "$IOS_DIR/Scripts/phonon-voices.py" "$OUT"
echo "Phonon is in $OUT with $(ls "$OUT/voices" | wc -l | tr -d ' ') voices ($own of your own)."
