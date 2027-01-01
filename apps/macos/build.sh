#!/bin/bash
# Builds build/Saylet.app. Needs the Xcode command line tools, Rust and CMake (not the last two if target/ has the
# libraries already).
#   ARCHS="arm64 x86_64"   what to build for (default: this Mac)
#   SIGN_ID="..."          a signing identity (default: your Apple Development one, else ad hoc)
#   VERSION=1.2.3          the version (default: the one in Info.plist)
#   BUNDLE_LANGS=en,hi     languages whose models are put into the app
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD; mac=$root/apps/macos; out=$root/build; app=$out/Saylet.app
archs=${ARCHS:-$(uname -m)}
export MACOSX_DEPLOYMENT_TARGET=13.0
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/models"
bins=()
for a in $archs; do
  t=${a/arm64/aarch64}-apple-darwin
  lib=$root/target/$t/release/libsaylet_core.a
  if command -v cargo >/dev/null; then
    cargo rustc -q -p saylet-core --release --features large --target "$t" --crate-type staticlib
    cmake -S engine/large -B "$root/target/$t/large" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$a" >/dev/null
    cmake --build "$root/target/$t/large" -j "$(sysctl -n hw.ncpu)" --target saylet_large >/dev/null
  elif [ ! -f "$lib" ]; then
    echo "Rust is missing: install it from https://rustup.rs" >&2; exit 1
  fi
  large=$(find "$root/target/$t/large" -name '*.a')
  # shellcheck disable=SC2086
  swiftc -O -swift-version 5 -target "$a-apple-macos13.0" -module-name Saylet -I "$mac/Modules" \
    "$mac"/Sources/*.swift "$lib" $large -lc++ \
    -framework Metal -framework MetalKit -framework Accelerate -o "$out/Saylet-$a"
  bins+=("$out/Saylet-$a")
done
lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Saylet"; rm "${bins[@]}"
cp "$mac/Info.plist" "$app/Contents/"; cp "$mac/AppIcon.icns" "$root/LICENSE" "$app/Contents/Resources/"
cp -R assets/fonts "$app/Contents/Resources/"
[ -z "${VERSION:-}" ] || for k in CFBundleShortVersionString CFBundleVersion; do plutil -replace $k -string "$VERSION" "$app/Contents/Info.plist"; done
langs=${BUNDLE_LANGS:-en,hi}
scripts/fetch_models.sh "$langs"
for f in silero_vad.onnx.gz tinypar.tpar.gz tinylid.bin.gz $(for l in ${langs//,/ }; do sed -n "s/^    (\"$l\", \"[^\"]*\", \"\(.*\)\"),/\1/p" core/src/catalog.rs; done); do
  cp "models/$f" "$app/Contents/Resources/models/"
done
# With an ad hoc signature macOS forgets the Accessibility permission on every rebuild.
id=${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development.*\)"/\1/p' | head -1)}
codesign --force --options runtime --entitlements "$mac/Saylet.entitlements" --sign "${id:--}" "$app"
rm -f "$out/Saylet-macos.zip"; ditto -c -k --keepParent "$app" "$out/Saylet-macos.zip"
echo "Built $app (signed: ${id:-ad hoc})"
