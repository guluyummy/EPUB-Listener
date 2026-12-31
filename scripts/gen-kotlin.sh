#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$ROOT_DIR/android/app/src/main/java"

export PATH="$HOME/.cargo/bin:$PATH"

echo "[1/2] Ensuring Rust epub-core & uniffi-bindgen are built..."
(cd "$ROOT_DIR" && cargo build --release -p epub-core -p uniffi-bindgen)

echo "[2/2] Generating Kotlin UniFFI bindings..."
mkdir -p "$OUT_DIR"
"$ROOT_DIR/target/release/uniffi-bindgen" generate \
  --library "$ROOT_DIR/target/release/libepub_core.dylib" \
  --language kotlin \
  --out-dir "$OUT_DIR"

echo "Generated Kotlin bindings in: $OUT_DIR"
