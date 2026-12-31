#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
JNILIBS_DIR="$ANDROID_DIR/app/src/main/jniLibs/arm64-v8a"
SHERPA_CACHE="/Users/qianyian/.pub-cache/hosted/pub.dev/sherpa_onnx_android_arm64-2.0.3/android/src/main/jniLibs/arm64-v8a"
NDK_BIN="/Users/qianyian/Library/Android/sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin"

export PATH="$HOME/.cargo/bin:$PATH"
export ANDROID_HOME="/Users/qianyian/Library/Android/sdk"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$NDK_BIN/aarch64-linux-android26-clang"
export CC_aarch64_linux_android="$NDK_BIN/aarch64-linux-android26-clang"
export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"

echo "[1/5] Cross-compiling Rust epub-core for aarch64-linux-android (Snapdragon ARM64)..."
(cd "$ROOT_DIR" && cargo build --release --target aarch64-linux-android -p epub-core)

echo "[2/5] Regenerating Kotlin UniFFI bindings..."
(cd "$ROOT_DIR" && cargo build --release -p epub-core -p uniffi-bindgen)
mkdir -p "$ANDROID_DIR/app/src/main/java"
"$ROOT_DIR/target/release/uniffi-bindgen" generate \
  --library "$ROOT_DIR/target/release/libepub_core.dylib" \
  --language kotlin \
  --out-dir "$ANDROID_DIR/app/src/main/java"

echo "[3/5] Staging arm64-v8a native libraries (epub_core + sherpa-onnx + onnxruntime)..."
mkdir -p "$JNILIBS_DIR"
cp "$ROOT_DIR/target/aarch64-linux-android/release/libepub_core.so" "$JNILIBS_DIR/libepub_core.so"
cp "$SHERPA_CACHE/libonnxruntime.so" "$JNILIBS_DIR/libonnxruntime.so"
cp "$SHERPA_CACHE/libsherpa-onnx-c-api.so" "$JNILIBS_DIR/libsherpa-onnx-c-api.so"
# Remove older starter file if it conflicts with MainActivity.kt
rm -f "$ANDROID_DIR/app/src/main/java/com/epublistener/ReaderScreen.kt"

echo "[4/5] Ensuring Gradle wrapper is present..."
if [ ! -f "$ANDROID_DIR/gradlew" ]; then
  cp "/Volumes/external/workplace/epub_listener_v63/android/gradlew" "$ANDROID_DIR/gradlew"
  mkdir -p "$ANDROID_DIR/gradle/wrapper"
  cp -R "/Volumes/external/workplace/epub_listener_v63/android/gradle/wrapper/"* "$ANDROID_DIR/gradle/wrapper/"
  chmod +x "$ANDROID_DIR/gradlew"
fi

echo "[5/5] Building Android APK (arm64-v8a with bundled 10-voice Kokoro INT8)..."
(cd "$ANDROID_DIR" && ./gradlew :app:assembleRelease --no-daemon)

APK_SRC="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"
mkdir -p "$ROOT_DIR/build"
cp "$APK_SRC" "$ROOT_DIR/build/epub_listener_rust_snapdragon_arm64.apk"
ls -lh "$ROOT_DIR/build/epub_listener_rust_snapdragon_arm64.apk"
echo "APK ready: $ROOT_DIR/build/epub_listener_rust_snapdragon_arm64.apk"
