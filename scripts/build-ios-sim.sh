#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APPLE_DIR="$ROOT_DIR/apple/EpubListenerApp"
FLUID_DIR="$ROOT_DIR/apple/Vendor/FluidAudio"
FLUID_DD="$ROOT_DIR/build/fluidaudio-ios-dd"
FLUID_PRODUCTS="$FLUID_DD/Build/Products/Release-iphonesimulator"
IOS_BUILD_DIR="$ROOT_DIR/build/ios-sim-obj"
APP_BUNDLE="$ROOT_DIR/build/EpubListener-iOS.app"
BUNDLE_ID="com.epublistener.rust"

export PATH="$HOME/.cargo/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET="17.0"

IOS_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
TARGET_TRIPLE="arm64-apple-ios17.0-simulator"

echo "[1/6] Cross-compiling Rust epub-core for aarch64-apple-ios-sim (release)..."
(cd "$ROOT_DIR" && cargo build --release --target aarch64-apple-ios-sim -p epub-core)

echo "[2/6] Regenerating Swift UniFFI bindings..."
(cd "$ROOT_DIR" && cargo build --release -p epub-core -p uniffi-bindgen)
GEN_DIR="$ROOT_DIR/target/uniffi-swift"
rm -rf "$GEN_DIR" "$IOS_BUILD_DIR"
mkdir -p "$GEN_DIR" "$IOS_BUILD_DIR" \
  "$APPLE_DIR/Sources/CEpubCoreFFI/include" \
  "$APPLE_DIR/Sources/EpubCoreBindings"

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
cp "$GEN_DIR/epub_core.swift" "$APPLE_DIR/Sources/EpubCoreBindings/epub_core.swift"

echo "[3/6] Ensuring FluidAudio SDK is built for iOS Simulator..."
if [ ! -f "$FLUID_PRODUCTS/FluidAudio.o" ]; then
  (cd "$FLUID_DIR" && xcodebuild build -scheme FluidAudio \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$FLUID_DD" \
    -configuration Release \
    CODE_SIGNING_ALLOWED=NO)
fi

echo "[4/6] Compiling EpubCoreBindings + EpubListenerApp (with FluidAudio Kokoro CoreML)..."
xcrun --sdk iphonesimulator swiftc \
  -target "$TARGET_TRIPLE" \
  -sdk "$IOS_SDK" \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -module-name EpubCoreBindings \
  -I "$APPLE_DIR/Sources/CEpubCoreFFI/include" \
  -emit-module \
  -emit-module-path "$IOS_BUILD_DIR/EpubCoreBindings.swiftmodule" \
  -emit-object \
  -o "$IOS_BUILD_DIR/EpubCoreBindings.o" \
  "$APPLE_DIR/Sources/EpubCoreBindings/epub_core.swift"

ar rcs "$IOS_BUILD_DIR/libEpubCoreBindings.a" "$IOS_BUILD_DIR/EpubCoreBindings.o"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Frameworks"

# Embed libepub_core.dylib inside Frameworks/ with @rpath so its Rust std symbols
# stay isolated from FluidAudio's libtext_processing_rs.a (no duplicate _rust_eh_personality).
cp "$ROOT_DIR/target/aarch64-apple-ios-sim/release/libepub_core.dylib" "$APP_BUNDLE/Frameworks/libepub_core.dylib"
install_name_tool -id "@rpath/libepub_core.dylib" "$APP_BUNDLE/Frameworks/libepub_core.dylib"
codesign --force --sign - "$APP_BUNDLE/Frameworks/libepub_core.dylib"

# Embed SherpaOnnxC.framework & onnxruntime.framework (iOS Simulator slice) for ZipVoice 123M CPU.
SHERPA_IOS_DIR="$ROOT_DIR/build/sherpa-ios-xcframework"
if [ -d "$SHERPA_IOS_DIR/sherpa-onnx.xcframework/ios-arm64_x86_64-simulator/SherpaOnnxC.framework" ]; then
  cp -R "$SHERPA_IOS_DIR/sherpa-onnx.xcframework/ios-arm64_x86_64-simulator/SherpaOnnxC.framework" "$APP_BUNDLE/Frameworks/"
  cp -R "$SHERPA_IOS_DIR/onnxruntime.xcframework/ios-arm64_x86_64-simulator/onnxruntime.framework" "$APP_BUNDLE/Frameworks/"
  codesign --force --sign - "$APP_BUNDLE/Frameworks/onnxruntime.framework"
  codesign --force --sign - "$APP_BUNDLE/Frameworks/SherpaOnnxC.framework"
fi

xcrun --sdk iphonesimulator swiftc \
  -target "$TARGET_TRIPLE" \
  -sdk "$IOS_SDK" \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -module-name EpubListenerApp \
  -I "$IOS_BUILD_DIR" \
  -I "$APPLE_DIR/Sources/CEpubCoreFFI/include" \
  -I "$FLUID_PRODUCTS" \
  -I "$FLUID_PRODUCTS/include" \
  -I "$FLUID_PRODUCTS/include/CNemoTextProcessing" \
  -I "$FLUID_DIR/Sources/FastClusterWrapper/include" \
  -I "$FLUID_DIR/Sources/MachTaskSelfWrapper/include" \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  "$IOS_BUILD_DIR/libEpubCoreBindings.a" \
  "$APP_BUNDLE/Frameworks/libepub_core.dylib" \
  "$FLUID_PRODUCTS/FluidAudio.o" \
  "$FLUID_PRODUCTS/FastClusterWrapper.o" \
  "$FLUID_PRODUCTS/MachTaskSelfWrapper.o" \
  "$FLUID_PRODUCTS/LuxTtsG2pResources.o" \
  "$FLUID_PRODUCTS/libtext_processing_rs.a" \
  -lc++ \
  -framework UIKit \
  -framework SwiftUI \
  -framework CoreML \
  -framework Accelerate \
  -framework NaturalLanguage \
  -framework Metal \
  -framework MetalPerformanceShaders \
  -framework AVFoundation \
  -framework MediaPlayer \
  -framework Security \
  -framework SystemConfiguration \
  -framework UniformTypeIdentifiers \
  -o "$APP_BUNDLE/EpubListenerApp" \
  "$APPLE_DIR/Sources/EpubListenerApp/EpubListenerApp.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Design/LiquidGlassTokens.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Audio/AudioEnginePlayer.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Audio/KokoroCoreMLService.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/ViewModels/LibraryStore.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Views/BookshelfSidebar.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Views/ReaderView.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Views/GlassPlayerBar.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Views/SettingsView.swift" \
  "$APPLE_DIR/Sources/EpubListenerApp/Views/ContentView.swift"

echo "[5/6] Bundling Kokoro CoreML (ANE-zh) & ZipVoice 123M INT8 models & Info.plist..."
if [ -d "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml" ]; then
  mkdir -p "$APP_BUNDLE/KokoroModels"
  cp -R "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml" "$APP_BUNDLE/KokoroModels/"
fi
if [ -d "$ROOT_DIR/android/app/src/main/assets/models/zipvoice" ]; then
  mkdir -p "$APP_BUNDLE/ZipVoiceModels"
  cp -R "$ROOT_DIR/android/app/src/main/assets/models/zipvoice/." "$APP_BUNDLE/ZipVoiceModels/"
fi
if [ -d "$FLUID_PRODUCTS/FluidAudio_LuxTtsG2pResources.bundle" ]; then
  cp -R "$FLUID_PRODUCTS/FluidAudio_LuxTtsG2pResources.bundle" "$APP_BUNDLE/"
fi

cat > "$APP_BUNDLE/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>听书</string>
    <key>CFBundleExecutable</key>
    <string>EpubListenerApp</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>听书</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSRequiresIPhoneOS</key>
    <true/>
    <key>LSSupportsOpeningDocumentsInPlace</key>
    <true/>
    <key>UIFileSharingEnabled</key>
    <true/>
    <key>MinimumOSVersion</key>
    <string>17.0</string>
    <key>UIDeviceFamily</key>
    <array>
        <integer>1</integer>
        <integer>2</integer>
    </array>
    <key>UILaunchScreen</key>
    <dict/>
    <key>UIBackgroundModes</key>
    <array>
        <string>audio</string>
    </array>
    <key>UISupportedInterfaceOrientations</key>
    <array>
        <string>UIInterfaceOrientationPortrait</string>
        <string>UIInterfaceOrientationLandscapeLeft</string>
        <string>UIInterfaceOrientationLandscapeRight</string>
    </array>
</dict>
</plist>
EOF

codesign --force --sign - "$APP_BUNDLE"

echo "[6/6] Installing & launching on booted iPhone Simulator..."
xcrun simctl terminate booted "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install booted "$APP_BUNDLE"
xcrun simctl launch booted "$BUNDLE_ID"
echo "Launched $BUNDLE_ID with bundled Kokoro CoreML ANE-zh on booted simulator!"
