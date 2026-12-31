#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APPLE_DIR="$ROOT_DIR/apple/EpubListenerApp"

export PATH="$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="14.0"

echo "[1/5] Building Rust epub-core (release) & uniffi-bindgen..."
(cd "$ROOT_DIR" && cargo build --release -p epub-core -p uniffi-bindgen)

echo "[2/5] Generating Swift UniFFI bindings..."
GEN_DIR="$ROOT_DIR/target/uniffi-swift"
rm -rf "$GEN_DIR"
mkdir -p "$GEN_DIR" \
  "$APPLE_DIR/Sources/CEpubCoreFFI/include" \
  "$APPLE_DIR/Sources/EpubCoreBindings" \
  "$APPLE_DIR/Libs"

"$ROOT_DIR/target/release/uniffi-bindgen" generate \
  --library "$ROOT_DIR/target/release/libepub_core.dylib" \
  --language swift \
  --out-dir "$GEN_DIR"

cp "$GEN_DIR/epub_coreFFI.h" "$APPLE_DIR/Sources/CEpubCoreFFI/include/epub_coreFFI.h"
cat > "$APPLE_DIR/Sources/CEpubCoreFFI/include/module.modulemap" <<'EOF'
module epub_coreFFI {
    header "epub_coreFFI.h"
    export *
}
EOF
cat > "$APPLE_DIR/Sources/CEpubCoreFFI/shim.c" <<'EOF'
// Empty translation unit so SwiftPM builds CEpubCoreFFI as a C module.
void epub_core_ffi_shim_anchor(void) {}
EOF

cp "$GEN_DIR/epub_core.swift" "$APPLE_DIR/Sources/EpubCoreBindings/epub_core.swift"
cp "$ROOT_DIR/target/release/libepub_core.a" "$APPLE_DIR/Libs/libepub_core.a"

echo "[3/5] Building macOS SwiftUI app (EpubListenerApp)..."
(cd "$APPLE_DIR" && swift build -c release)

echo "[4/5] Packaging macOS .app bundle (with Kokoro CoreML ANE-zh)..."
APP_BUNDLE="$ROOT_DIR/build/EpubListener.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$APPLE_DIR/.build/release/EpubListenerApp" "$APP_BUNDLE/Contents/MacOS/EpubListenerApp"
if [ -d "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml" ]; then
  mkdir -p "$APP_BUNDLE/Contents/Resources/KokoroModels"
  cp -R "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml" "$APP_BUNDLE/Contents/Resources/KokoroModels/"
fi
cat > "$APP_BUNDLE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>EpubListenerApp</string>
    <key>CFBundleIdentifier</key>
    <string>com.epublistener.rust</string>
    <key>CFBundleName</key>
    <string>EPUB Listener</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.3.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "[5/5] Done!"
echo "App bundle: $APP_BUNDLE"
