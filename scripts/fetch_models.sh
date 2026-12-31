#!/bin/sh
# Downloads the model files for some languages into models/ (for tests and for bundling into an app).
# usage: scripts/fetch_models.sh en,hi
set -eu
cd "$(dirname "$0")/.."
base=$(sed -n 's/^pub const BASE_URL.*"\(http.*\)".*/\1/p' core/src/catalog.rs)
files="silero_vad.onnx.gz tinypar.tpar.gz tinylid.bin.gz"
for l in $(echo "$1" | tr ',' ' '); do
  f=$(sed -n "s/^    (\"$l\", \"[^\"]*\", \"\(.*\)\"),/\1/p" core/src/catalog.rs)
  [ -n "$f" ] || { echo "unknown language: $l" >&2; exit 1; }
  files="$files $f"
done
mkdir -p models
for f in $files; do
  [ -f "models/$f" ] || { curl -fL --retry 3 -o "models/$f.part" "$base$f" && mv "models/$f.part" "models/$f"; }
  want=$(sed -n "s/^    (\"$f\", [0-9]*, \"\(.*\)\"),/\1/p" core/src/catalog.rs)
  got=$( (sha256sum "models/$f" 2>/dev/null || shasum -a 256 "models/$f") | cut -d' ' -f1)
  [ "$want" = "$got" ] || { echo "$f: wrong checksum" >&2; rm "models/$f"; exit 1; }
done
