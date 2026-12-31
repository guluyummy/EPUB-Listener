# EPUB Listener (Rust Core + UniFFI + Native SwiftUI / Android Compose)

基于 **Rust Core (`UniFFI`) + 双端原生 UI + 双端内置 Kokoro-82M v1.1 离线语音模型** 构建的跨平台听书应用：

- **`crates/epub-core`**：共享 Rust 业务核心（通过 Mozilla `UniFFI` 自动生成 Swift 与 Kotlin 绑定）
  - **电子书解析**：原生 EPUB2/EPUB3（`container.xml` / OPF / NCX & NAV 目录 / 封面图 / Windows 反斜杠与大小写兜底）、TXT（UTF-8/UTF-16/GB18030 自动解码 + 中英章节切分）、HTML 结构化块解析
  - **文本清洗与智能分句**：LaTeX 公式保护、实体/脚注/页码清理、25~45~60 字智能分句
  - **音频 DSP**：Float32 降噪门限、峰值归一化、淡入淡出与规范 RIFF WAV 子块解析
  - **离线 & 在线 TTS**：Android 端通过精确 C-ABI 动态加载 `libsherpa-onnx-c-api.so` + `libonnxruntime.so` 运行内置 Kokoro INT8；同时支持 OpenAI / 阿里云百炼 Qwen 在线 TTS API
  - **本地持久化**：FNV-1a 64-bit 确定性书籍去重 ID、iOS 沙盒容器 UUID 重装自愈、原子 JSON 进度持久化
- **`apple/EpubListenerApp`**：原生 iOS + macOS SwiftUI 应用（遵循 Liquid Glass 设计规范，无彩虹流光）
  - 内置 **`FluidAudio` + `Kokoro-82M v1.1-zh` CoreML（`ANE-zh` 7 阶段 `.mlmodelc` + g2pW + 10 款精选音色）**，真机走 Apple Neural Engine + GPU/CPU 混合加速
  - 原生 `AVAudioEngine` + `AVAudioUnitTimePitch` + `AVAudioSession(.playback)` + `MPNowPlayingInfoCenter` 锁屏播控
- **`android/`**：原生 Android Jetpack Compose（Material 3）应用
  - 内置 **裁剪版 `kokoro-int8-multi-lang-v1_1`（10 款精选音色，53.8 MB → 5.22 MB）+ `arm64-v8a` `sherpa-onnx` + `onnxruntime`**，默认面向骁龙 ARM64 CPU/XNNPACK（支持 2/4/6/8 线程与实验性 NNAPI 切换）

## 一键构建命令

```bash
# 1. Rust 单元测试与 Clippy 检查
cargo clippy --all-targets -- -D warnings && cargo test -p epub-core

# 2. 构建并安装到当前打开的 iPhone 模拟器（内置 Kokoro CoreML）
./scripts/build-ios-sim.sh

# 3. 构建 Android 骁龙 ARM64 APK（内置 10 音色 Kokoro INT8）
./scripts/build-android-apk.sh
# 产物：build/epub_listener_rust_snapdragon_arm64.apk
```
