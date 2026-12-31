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

SWIFT_SOURCES=()
while IFS= read -r file; do
  SWIFT_SOURCES+=("$file")
done < <(find "$APPLE_DIR/Sources/EpubListenerApp" -name "*.swift" | sort)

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
  "${SWIFT_SOURCES[@]}"

echo "[5/6] Bundling slimmed Kokoro CoreML (fp16, bilingual zh+en G2P) & Info.plist..."
if [ -d "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml" ]; then
  mkdir -p "$APP_BUNDLE/KokoroModels/kokoro-82m-coreml"
  rsync -a --exclude 'g2pw' --exclude 'KokoroVocoder_v2.mlmodelc' \
    "$ROOT_DIR/models/kokoro-ios-coreml/kokoro-82m-coreml/" \
    "$APP_BUNDLE/KokoroModels/kokoro-82m-coreml/"
fi
if [ -f "$ROOT_DIR/android/app/src/main/assets/models/kokoro/lexicon-us-en.txt" ]; then
  cp "$ROOT_DIR/android/app/src/main/assets/models/kokoro/lexicon-us-en.txt" \
    "$APP_BUNDLE/KokoroModels/lexicon-us-en.txt"
fi
if [ -d "$FLUID_PRODUCTS/FluidAudio_LuxTtsG2pResources.bundle" ]; then
  cp -R "$FLUID_PRODUCTS/FluidAudio_LuxTtsG2pResources.bundle" "$APP_BUNDLE/"
fi

if [ -d "$APPLE_DIR/Resources/Assets.xcassets" ]; then
  xcrun actool "$APPLE_DIR/Resources/Assets.xcassets" \
    --compile "$APP_BUNDLE" \
    --platform iphonesimulator \
    --minimum-deployment-target 17.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$IOS_BUILD_DIR/assetcatalog_info.plist" >/dev/null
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
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIcons</key>
    <dict>
        <key>CFBundlePrimaryIcon</key>
        <dict>
            <key>CFBundleIconFiles</key>
            <array>
                <string>AppIcon60x60</string>
            </array>
            <key>CFBundleIconName</key>
            <string>AppIcon</string>
        </dict>
    </dict>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>听书</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.3.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSRequiresIPhoneOS</key>
    <true/>
    <key>LSSupportsOpeningDocumentsInPlace</key>
    <true/>
    <key>UIFileSharingEnabled</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>EPUB Document</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>org.idpf.epub-container</string>
                <string>public.plain-text</string>
                <string>public.html</string>
            </array>
        </dict>
    </array>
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
