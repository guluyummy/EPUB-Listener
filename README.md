# 听书 · EPUB Listener

**简体中文** | [English](./README_EN.md)

一款专为沉浸式听书打造的跨平台 **离线优先有声电子书阅读器**，采用 **Rust 核心（UniFFI）** + **原生 SwiftUI（iOS / macOS）** + **原生 Jetpack Compose（Android）** 重构，搭配 **Apple Books 风格极简黑白** 界面设计。双端内置 **Kokoro-82M v1.1 多语种离线语音引擎**（原生支持中英无缝混读与段落级连贯朗读），同时支持系统语音与自建本地/云端 TTS 后端，兼顾零延迟离线可用性与高拟真音质。

**支持格式**：EPUB / TXT / HTML

> **当前版本**：v0.3.0（Rust Core + 原生双端重构版，支持中英双语界面）
> **客户端形态**：共享 Rust 核心（`epub-core`）+ SwiftUI（iOS 17+ / macOS）+ Jetpack Compose（Android ARM64）
> **安装包**：iOS 未签名 `EpubListener-iOS.ipa`（**99 MB**）/ Android `epub_listener_rust_snapdragon_arm64.apk`（**110 MB**）

---

## 支持的文档格式

| 格式 | 扩展名 | 支持状态 | 特性说明 |
| :--- | :--- | :--- | :--- |
| **EPUB** | `.epub` | ✅ 完整支持 | 电子书标准格式，支持 OPF/NCX 章节目录、正文块提取、封面提取、书名作者元数据 |
| **TXT** | `.txt` | ✅ 完整支持 | 纯文本格式，自动识别 UTF-8 / GBK / GB18030 编码，智能识别中英文章节标题与长文本分段 |
| **HTML** | `.html`, `.htm` | ✅ 完整支持 | 网页与单页文档，自动剥离脚本与样式标签、按段落/标题分块提取正文 |

---

## 核心特性

### 1. Apple Books 风格极简黑白视觉体验

- **克制高级的黑白双主题**：摒弃冷冰冰的“工具软件蓝”与冗余色块，深色模式采用苹果经典深灰底（`#131314` / `#1E1F20`）配暖白高亮（`#F5F5F7`），浅色模式采用经典白灰底（`#F2F2F7` / `#FFFFFF`）配墨黑高亮（`#1C1C1E`），开关保留苹果原生柔和绿（`#30D158` / `#34C759`）。
- **所见即所得的设置页**：
  - **外观三联迷你缩略卡**：横向三张小界面缩略图（跟随系统 / 浅色 / 深色），点击即刻生效并持久化。
  - **实时字号预览**：正文字号滑块（14–26 pt）上方内嵌两行衬线体示例正文，拖动滑块实时缩放。
  - **紧凑引擎与试听**：选中引擎标题旁直接挂极小 `● 已就绪` 状态标签，试听按钮内嵌至音色行右侧。
- **直觉手势交互**：
  - **迷你播放条**：暂停时保持常驻不消失，点击展开全屏朗读页，**左右侧滑**可流畅滑走并停止播放。
  - **书架侧滑删除**：书架列表支持左滑删除书籍并同步清理进度，iOS 端显式使用系统红底白图标确保高对比度。

### 2. Rust 核心解析与阅读进度管理

- **跨平台共享引擎**：电子书解析、文本清洗、中英文智能分句、书架去重导入、进度与设置持久化全部下沉到 `crates/epub-core`，通过 UniFFI 自动生成类型安全的 Swift 与 Kotlin 绑定。
- **沙盒路径自愈**：重装 App 或 iOS 模拟器容器 UUID 变化时，Rust 存储层自动修复已导入书籍的沙盒路径，书架与进度不丢失。
- **双视图与逐句跟随**：支持整篇阅读视图与逐句高亮，点击任意句子立即跳转朗读，并集成锁屏、控制中心与耳机线控。

### 3. 离线优先 + 云端算力三引擎架构

- **Kokoro（离线朗读，默认）**：内置 **Kokoro-82M v1.1 多语种模型** 与 10 款精选音色（8 款中文男女声 + 2 款英文女声），**全程零联网、原生中英混读**：
  - **iOS 端（CoreML ANE）**：通过 `FluidAudio` 跑在 Apple Neural Engine 上；已剔除 152 MB 的 CPU `g2pw` 与 47 MB 重复 fp32 声码器，锁定高速 **fp16 声码器**，并内置 12 万词美式英文 IPA 词典（`lexicon-us-en.txt`），使单模型同音色无缝混读中英文。配合 **3 句后台滑动预合成窗口**（打开书籍即静默预合成当前句与后 2 句），点击播放近乎 0ms 秒出声。
  - **Android 端（sherpa-onnx ARM64）**：通过 Rust C-API 动态加载 `libsherpa-onnx-c-api.so` + `libonnxruntime.so`，运行裁剪后的 10 音色 INT8 量化模型，内置中英双语词典并自带中文句号 `。` 防误读预处理。
- **系统语音**：直接调用 `AVSpeechSynthesizer` / Android `TextToSpeech`，零模型加载、即点即读。
- **在线语音**：支持 **OpenAI 兼容接口（`/v1/audio/speech`）** 与 **通义语音（DashScope）**，可无缝对接自建本地语音服务器（如 Apple Silicon Mac 上的 `mlx-audio` + Qwen3-TTS，或 Windows GPU 上的 GPT-SoVITS）。

### 4. 音频后处理与播控细节

| 能力 | 说明 |
| :--- | :--- |
| **音频后处理（Rust DSP）** | 轻度/深度噪声门控、-1 dBFS 峰值归一化、8ms/12ms 无爆音淡入淡出与标准 WAV 封装 |
| **倍速调节** | 支持 `0.85×` / `1.0×` / `1.25×` / `1.5×` / `1.75×` 快捷切换并随书记忆 |
| **预合成缓存** | iOS 端打开章节即后台预合成当前句 + 后 2 句，播控切换零卡顿 |
| **断点续播** | 精确记录书籍、章节索引、句子索引与语速，下次打开自动定位 |
| **系统级播控** | iOS `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` 后台音频与锁屏控制 |

---

## 平台支持

| 平台 | 状态 | 离线语音方案 | 关键配置 |
| :--- | :--- | :--- | :--- |
| **iOS** | ✅ 完整支持 | Kokoro-82M CoreML（fp16 ANE + 双语 IPA） | 最低 **iOS 17.0+**；`UIBackgroundModes: audio`；IPA 约 **97 MB** |
| **Android** | ✅ 完整支持 | Kokoro-82M INT8（sherpa-onnx `arm64-v8a`） | 最低 **Android 8.0 (API 26)**，针对骁龙 ARM64 优化；APK 约 **171 MB** |
| **macOS** | ✅ 支持 | Kokoro-82M CoreML / 系统语音 / 在线语音 | 原生 SwiftUI 侧栏布局，支持 `⌘O` 导入与系统菜单播控 |

---

## 技术栈说明

- **共享核心**：Rust（`epub-core`）+ `uniffi` 0.29 + `serde_json` + `zip` + `quick-xml` + `encoding_rs` + `ureq`
- **iOS / macOS 客户端**：原生 SwiftUI + `AVAudioEngine` + `FluidAudio`（Kokoro 7 阶段 CoreML 管线）+ 自研 `EnglishLexiconG2P`（美式英文 IPA 映射）
- **Android 客户端**：原生 Jetpack Compose + Material 3 + `sherpa-onnx` C-API（`libsherpa-onnx-c-api.so` / `libonnxruntime.so`）+ `MediaPlayer` / `TextToSpeech`
- **构建体系**：纯脚本自动化交叉编译（`cargo` + `uniffi-bindgen` + `swiftc` / `xcodebuild` + Gradle 9 / AGP 9）

---

## 系统架构

```text
+------------------------------------------------------------------------+
|                Native Clients (SwiftUI / Jetpack Compose)              |
|  Bookshelf · FullPlayer · MiniPlayerBar · Settings (Monochrome UI)     |
+------------------------------------+-----------------------------------+
                                     | UniFFI (Swift / Kotlin Bindings)
                                     v
+------------------------------------------------------------------------+
|                        Rust Core (epub-core)                           |
|  EPUB/TXT/HTML Parser · SentenceSplitter · LocalStore · Audio DSP      |
+------------------------+---------------------------+-------------------+
                         |                           |
         Offline Mode    |                           | Online Mode
                         v                           v
      +-----------------------------------+   +---------------------------+
      | iOS: FluidAudio CoreML (ANE fp16) |   | OpenAI /v1/audio/speech   |
      |      + US-EN IPA Lexicon (130MB)  |   | Qwen DashScope TTS API    |
      | Android: sherpa-onnx INT8 (ARM64) |   | (e.g. Mac mlx-audio /     |
      +-----------------------------------+   |  Qwen3-TTS / GPT-SoVITS)  |
                                              +---------------------------+
```

---

## 快速开始

### 模式 A：本地离线听书（默认，开箱即用）

1. 安装 `EpubListener-iOS.ipa` 或 `epub_listener_rust_snapdragon_arm64.apk`。
2. 首次启动自带示例书《山谷听风》，也可点击书架右上角 `+` 导入本地 `.epub` / `.txt` / `.html` 电子书。
3. 默认即为 **Kokoro（离线朗读）**，无需任何网络配置，点击任意句子即可开始中英混读。

### 模式 B：连接自建本地语音服务器（以 MacBook Pro M 系列为例）

如果你想在局域网内把 Apple Silicon Mac 当成高拟真语音服务器（例如跑 `mlx-audio` + **Qwen3-TTS**）：

1. 在 Mac 上启动 OpenAI 兼容语音服务（默认监听 `8000` 端口）：
   ```bash
   pip install -U mlx-audio
   mlx_audio.server --model qwen3-tts --host 0.0.0.0 --port 8000
   ```
2. 在手机 App 中进入 **设置 → 朗读引擎 → 在线语音 → OpenAI 兼容**：
   - **接口地址**：`http://<你的Mac局域网IP>:8000/v1/audio/speech`
   - **密钥**：填写任意非空字符串（如 `local`）
   - **模型 / 音色**：填写服务端对应名称
3. 点击音色旁的 **试听** 验证连通即可使用。

---

## 目录结构

```text
.
├── Cargo.toml                      # Rust Workspace 配置
├── crates/
│   └── epub-core/                  # 共享 Rust 核心库（UniFFI）
│       └── src/
│           ├── lib.rs              # EpubCoreEngine 导出接口与单元测试
│           ├── models.rs           # Book / Chapter / AppSettings / AppearanceMode / TtsConfig
│           ├── parser/             # epub.rs / txt.rs / html.rs 解析器
│           ├── text.rs             # 文本清洗与智能分句器
│           ├── storage.rs          # 本地持久化与沙盒路径自愈
│           ├── tts.rs              # TTS 路由与在线 HTTP 客户端
│           ├── kokoro_sherpa.rs    # Android sherpa-onnx C-API 动态加载器
│           ├── audio_dsp.rs        # 降噪门限、峰值归一化与 WAV 编解码
│           └── demo_book.rs        # 内置示例书生成
├── apple/
│   └── EpubListenerApp/            # 原生 SwiftUI 客户端（iOS / macOS）
│       └── Sources/EpubListenerApp/
│           ├── Audio/              # AudioEnginePlayer / KokoroCoreMLService / EnglishLexiconG2P
│           ├── Design/             # LiquidGlassTokens（黑白主题） / GlassComponents
│           ├── ViewModels/         # LibraryStore（书架、播放与 3 句预合成）
│           └── Views/              # BookshelfSidebar / ReaderView / GlassPlayerBar / SettingsView / AppearanceThumbnailButton
├── android/                        # 原生 Jetpack Compose 客户端
│   └── app/src/main/java/com/epublistener/
│       ├── MainActivity.kt         # 应用入口与导航壳层
│       ├── LibraryViewModel.kt     # ViewModel 与 Rust 核心桥接
│       ├── AudioPlayerManager.kt   # 音频播放与系统 TTS
│       ├── BundledModelInstaller.kt# 首次启动模型解压器
│       └── ui/                     # Theme / BookshelfTab / PlayerScreens / SettingsTab
├── scripts/
│   ├── fetch-ios-kokoro-coreml.py  # 下载 iOS Kokoro CoreML 模型
│   ├── trim-android-kokoro.py      # 裁剪 Android 10 音色 Kokoro INT8 模型
│   ├── build-ios-sim.sh            # 一键构建并部署到 iOS 模拟器
│   ├── build-ios-ipa.sh            # 一键构建真机未签名 IPA
│   ├── build-apple.sh              # 构建 macOS / Apple 产物
│   └── build-android-apk.sh        # 一键构建 Android ARM64 Release APK
└── README.md
```

---

## UI 设计规范（Apple Books 极简黑白）

| 视觉层级 | 浅色模式 | 深色模式 | 用途 |
| :--- | :---: | :---: | :--- |
| **Background** | `#F2F2F7` | `#131314` | 页面主背景底色 |
| **Card** | `#FFFFFF` | `#1E1F20` | 分组列表卡片、书架卡片、迷你播放条 |
| **Panel** | `#E5E5EA` | `#2C2C2E` | 次级胶囊与无封面占位底色 |
| **Accent** | `#1C1C1E` | `#F5F5F7` | 选中 Tab、滑杆、对勾、主播放按钮填充 |
| **On Accent** | `#FFFFFF` | `#131314` | 主播放按钮反色图标 |
| **Switch / Ready** | `#34C759` | `#30D158` | 原生开关与引擎已就绪绿点 |
| **Destructive** | `#FF3B30` | `#FF453A` | 侧滑删除按钮 |

---

## 安装与隐私说明

- **iOS 安装**：`build/EpubListener-iOS.ipa`（97 MB）为真机 `arm64` 未签名/自签名包，可使用 AltStore、SideStore、Sideloadly 或 TrollStore 安装。
- **Android 安装**：`build/epub_listener_rust_snapdragon_arm64.apk`（171 MB）仅含 `arm64-v8a`，直接安装即可，首次启动会自动将内置 Kokoro 模型解压至应用私有目录。
- **隐私承诺**：
  - 离线模式**全程零联网**，书籍内容、合成音频与阅读进度全部仅保存在本机沙盒。
  - 在线模式仅将当前待朗读句子发送到你自己配置的接口地址。
  - 不内置任何第三方统计、广告或遥测 SDK。

---

## 本地构建与校验

```bash
# 1. 运行 Rust 核心单元测试（7 项全通过）
cargo test -p epub-core

# 2. 首次构建前拉取离线模型（模型文件不纳入 Git）
python3 scripts/fetch-ios-kokoro-coreml.py
python3 scripts/trim-android-kokoro.py

# 3. 构建并部署到已启动的 iOS 模拟器
./scripts/build-ios-sim.sh

# 4. 打包 iOS 真机未签名 IPA（输出 build/EpubListener-iOS.ipa）
./scripts/build-ios-ipa.sh

# 5. 构建 Android ARM64 Release APK（输出 build/epub_listener_rust_snapdragon_arm64.apk）
./scripts/build-android-apk.sh
```

---

## 质量现状

| 指标 | 结果 |
| :--- | :--- |
| Rust 核心测试 (`cargo test -p epub-core`) | **7/7 全部通过**，0 warning |
| iOS 真机包 (`EpubListener-iOS.ipa`) | **97 MB**（解压后 130 MB，含 Kokoro CoreML fp16 + 英文 IPA 词典） |
| Android 正式包 (`epub_listener_rust_snapdragon_arm64.apk`) | **171 MB**（含 10 音色 Kokoro INT8 + `sherpa-onnx` ARM64），0 warning |
| 代码架构 | Android Compose / iOS SwiftUI / Rust Core 全部完成模块化拆分 |

---

## 开源协议

本项目已开源，欢迎自用与二次开发。
