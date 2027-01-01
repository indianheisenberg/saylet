#!/bin/sh
# Builds the animations into public/motion, and what the demo needs into public/demo: the speech engine, and the models
# for English and Hindi. Needs Node, and Rust with the wasm32-unknown-unknown target.
set -eu
cd "$(dirname "$0")"
(cd motion && npm ci --no-audit --no-fund && npm run build)
RUSTFLAGS="-C target-feature=+simd128" cargo build --release --locked --target wasm32-unknown-unknown --manifest-path demo/Cargo.toml --target-dir ../target/web
../scripts/fetch_models.sh en,hi
mkdir -p public/demo
cp ../target/web/wasm32-unknown-unknown/release/saylet_web_demo.wasm public/demo/engine.wasm
for f in silero_vad.onnx tinypar.tpar en-ru-uk.tzf hi-mr-ur.tzf; do cp "../models/$f.gz" public/demo/; done
ls -l public/demo
