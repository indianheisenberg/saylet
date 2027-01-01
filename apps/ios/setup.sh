#!/bin/bash
# Prepares apps/ios for Xcode: builds the Rust core, puts the speech models in place, and makes Saylet.xcodeproj.
# Needs a Mac with Xcode, Rust (https://rustup.rs) and XcodeGen (brew install xcodegen).
#   LANGS=en,hi       languages to put into the app; those that share a model file come along (each file is ~40 MB)
#   TARGETS="..."     Rust targets to build (default: iPhone and Apple silicon simulator)
set -euo pipefail
cd "$(dirname "$0")/../.."
ios=apps/ios; out=$ios/build
langs=${LANGS:-en,hi} # built in; the others are downloaded when someone adds them
targets=${TARGETS:-aarch64-apple-ios aarch64-apple-ios-sim}
export IPHONEOS_DEPLOYMENT_TARGET=17.0
mkdir -p "$out"

rm -rf "$out/include" "$out/SayletCore.xcframework"; mkdir -p "$out/include"
cp core/include/saylet_core.h "$out/include/"
printf 'module CSaylet {\n    header "saylet_core.h"\n    export *\n}\n' > "$out/include/module.modulemap"
rustup target add $targets
libs=()
for t in $targets; do
  cargo rustc -q -p saylet-core --release --target "$t" --crate-type staticlib
  libs+=(-library "target/$t/release/libsaylet_core.a" -headers "$out/include")
done
xcodebuild -create-xcframework "${libs[@]}" -output "$out/SayletCore.xcframework"

# Unpacked, so that they are read where they are instead of keeping a second copy.
scripts/fetch_models.sh "$langs"
rm -rf "$out/SpeechModels"; mkdir -p "$out/SpeechModels"
for f in silero_vad.onnx.gz tinypar.tpar.gz tinylid.bin.gz \
  $(for l in ${langs//,/ }; do sed -n "s/^    (\"$l\", \"[^\"]*\", \"\(.*\)\"),/\1/p" core/src/catalog.rs; done); do
  gunzip -c "models/$f" > "$out/SpeechModels/${f%.gz}"
done
cp LICENSE "$out/LICENSE.txt"

icons=$ios/App/Assets.xcassets/AppIcon.appiconset
mkdir -p "$icons"
# the App Store refuses an icon with transparency
sips -s format jpeg -s formatOptions best assets/icon.png --out "$out/icon.jpg" >/dev/null
sips -s format png "$out/icon.jpg" --out "$icons/icon.png" >/dev/null

(cd $ios && xcodegen generate)
echo "Ready: open $ios/Saylet.xcodeproj"
