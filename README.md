# 听书 · EPUB Listener

基于 **Rust 核心（UniFFI）** 与 **原生 SwiftUI（iOS / macOS）+ Jetpack Compose（Android）** 构建的离线优先电子书听书应用。

内建 **Kokoro-82M v1.1 多语种离线语音**，支持中英无缝混读、逐句高亮跟读、锁屏媒体控制与多端统一的极简阅读体验。

---

## 核心特性

- **多格式电子书解析（Rust 核心）**
  - 支持导入 **EPUB**、**TXT**（自动识别 UTF-8 / GBK / GB18030 及章节切分）与 **HTML**。
  - 智能中英文分句、阅读进度自动持久化、去重导入与封面提取。
- **三引擎朗读与原生中英混读**
  - **Kokoro（离线朗读）**：内置 10 款精选音色（8 款中文男女声 + 2 款英文女声），无需联网即可高质量中英混读。
    - **iOS**：CoreML fp16 声码器（ANE 加速）+ 内置美式英文 12 万词 IPA 词典，包体瘦身至约 **130 MB**，配合 **3 句后台预合成缓存**实现点播即响。
    - **Android**：`sherpa-onnx` ARM64 INT8 量化模型（骁龙多核优化，APK 约 **171 MB**），内置中英双语词典与句号防误读预处理。
  - **系统语音**：零等待调用系统原生 `AVSpeechSynthesizer` / Android `TextToSpeech`。
  - **在线语音**：支持 **OpenAI 兼容接口（`/v1/audio/speech`）** 与 **通义语音（DashScope）**，可直接对接自建本地语音服务（如 Mac 上的 `mlx-audio` + Qwen3-TTS）。
- **克制耐看的阅读界面**
  - **Apple Books 风格极简黑白主题**：支持跟随系统 / 浅色 / 深色三态切换并持久化，设置页提供实时正文字号预览与三联迷你外观缩略卡。
  - **流畅手势**：底部迷你播放条在暂停时常驻、点击展开全屏朗读页、左右侧滑关闭并停止播放；书架列表支持左滑删除书籍。

---

## 项目结构

```text
.
├── crates/
│   └── epub-core/                  # 共享 Rust 核心库（UniFFI 导出）
│       └── src/
│           ├── parser/             # EPUB / TXT / HTML 解析器
│           ├── text.rs             # 文本清洗与智能分句
│           ├── storage.rs          # 书籍元数据、进度与设置持久化
│           ├── tts.rs              # 在线 / 离线 TTS 路由
│           ├── kokoro_sherpa.rs    # Android sherpa-onnx C-API 动态加载
│           ├── audio_dsp.rs        # 降噪、峰值归一化与 WAV 编解码
│           └── demo_book.rs        # 内置示例书生成
├── apple/
│   └── EpubListenerApp/            # 原生 SwiftUI 客户端（iOS 17+ / macOS）
│       └── Sources/EpubListenerApp/
│           ├── Audio/              # AVAudioEngine 播放器、Kokoro CoreML 与英文 IPA G2P
│           ├── Design/             # 极简黑白主题 Token 与组件
│           ├── ViewModels/         # 书架、播放与 3 句预合成状态管理
│           └── Views/              # 书架、朗读页、迷你播放条与设置页
├── android/                        # 原生 Jetpack Compose 客户端（ARM64）
│   └── app/src/main/java/com/epublistener/
│       ├── ui/                     # Theme / BookshelfTab / PlayerScreens / SettingsTab
│       ├── LibraryViewModel.kt     # 状态与 Rust 核心桥接
│       ├── AudioPlayerManager.kt   # 音频与系统 TTS 播放管理
│       └── BundledModelInstaller.kt# 首次启动内置模型解压
└── scripts/
    ├── fetch-ios-kokoro-coreml.py  # 拉取 iOS Kokoro CoreML 模型
    ├── trim-android-kokoro.py      # 裁剪 Android 10 音色 Kokoro INT8 模型
    ├── build-ios-sim.sh            # 一键构建并部署到 iOS 模拟器
    ├── build-apple.sh              # 构建 macOS / Apple 产物
    └── build-android-apk.sh        # 一键构建 Android ARM64 Release APK
```

---

## 开发与构建

### 环境要求

- **Rust**：`rustup` + 目标平台（`aarch64-apple-ios-sim`、`aarch64-linux-android`）
- **iOS / macOS**：macOS + Xcode（Swift 5.9+）
- **Android**：JDK 17 + Android SDK（`compileSdk 36`）+ NDK 28

### 1. 运行 Rust 核心测试

```bash
cargo test -p epub-core
```

### 2. 准备离线模型（首次构建）

> 仓库已通过 `.gitignore` 排除大体积模型权重与编译产物，首次构建前需拉取离线语音模型：

```bash
# 拉取 iOS CoreML 模型（ANE-zh）
python3 scripts/fetch-ios-kokoro-coreml.py

# 裁剪并准备 Android 10 音色 Kokoro INT8 模型
python3 scripts/trim-android-kokoro.py
```

### 3. 构建并运行到 iOS 模拟器

```bash
./scripts/build-ios-sim.sh
```

脚本会自动交叉编译 Rust 核心、生成 Swift UniFFI 绑定、打包精简后的 CoreML 模型（fp16 + 中英双语词典）并直接安装启动到当前已开启的 iPhone 模拟器。

### 4. 构建 Android ARM64 APK

```bash
./scripts/build-android-apk.sh
```

构建完成后 APK 位于 `build/epub_listener_rust_snapdragon_arm64.apk`。

---

## 进阶：对接自建本地语音服务器

如果你有 Apple Silicon Mac 或 GPU 主机，可以在局域网内启动任意支持 OpenAI `/v1/audio/speech` 协议的本地 TTS 服务（例如基于 Apple MLX 的 `mlx-audio` + Qwen3-TTS），随后在 App 的 **设置 → 朗读引擎 → 在线语音 → OpenAI 兼容** 中填入：

- **接口地址**：`http://<你的电脑局域网IP>:8000/v1/audio/speech`
- **密钥**：任意非空字符串（如 `local`）
- **模型 / 音色**：填写服务端对应的模型与音色名称即可
