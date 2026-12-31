# EPUB Listener

跨平台离线有声电子书阅读器（Rust Core + 原生 SwiftUI / Jetpack Compose + Kokoro-82M CoreML / sherpa-onnx / 在线 TTS API）。

- 支持格式：EPUB / TXT / HTML
- 朗读引擎：Kokoro（离线中英混读）/ 系统语音 / 在线语音（OpenAI 兼容 & 通义语音）
- 运行检查：`cargo test -p epub-core`
- iOS 模拟器构建：`./scripts/build-ios-sim.sh`
- iOS 真机未签名 IPA 构建：`./scripts/build-ios-ipa.sh`（产物 `build/EpubListener-iOS.ipa`）
- Android ARM64 APK 构建：`./scripts/build-android-apk.sh`（产物 `build/epub_listener_rust_snapdragon_arm64.apk`）
