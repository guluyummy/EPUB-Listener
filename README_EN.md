# EPUB Listener

[简体中文](./README.md) | **English**

An offline-first, cross-platform **audiobook & EPUB reader** built with a shared **Rust Core (UniFFI)** and native **SwiftUI (iOS / macOS)** + **Jetpack Compose (Android)** clients. Designed with an **Apple Books-inspired minimal monochrome UI** and bundled with **Kokoro-82M v1.1 multilingual offline TTS** (native Chinese + English mixed reading with cohesive paragraph-level synthesis), alongside System TTS and self-hosted/cloud OpenAI-compatible TTS servers.

**Supported Formats**: EPUB / TXT / HTML

> **Current Version**: v0.3.0 (Rust Core + Native SwiftUI & Compose, Bilingual ZH/EN UI)
> **Clients**: Shared Rust Core (`epub-core`) + SwiftUI (iOS 17+ / macOS) + Jetpack Compose (Android ARM64)
> **Packages**: iOS Unsigned `EpubListener-iOS.ipa` (**99 MB**) / Android `epub_listener_rust_snapdragon_arm64.apk` (**110 MB**)

---

## Supported Document Formats

| Format | Extensions | Status | Highlights |
| :--- | :--- | :--- | :--- |
| **EPUB** | `.epub` | ✅ Full Support | OPF/NCX table of contents, structured paragraphs/headings/quotes, cover & metadata extraction |
| **TXT** | `.txt` | ✅ Full Support | Auto encoding detection (UTF-8 / GBK / GB18030), smart chapter detection & auto-segmentation |
| **HTML** | `.html`, `.htm` | ✅ Full Support | Strips scripts/styles and extracts clean readable paragraphs & headings |

---

## Key Features

### 1. Apple Books Minimal Monochrome Design & Bilingual UI

- **Restrained Monochrome Themes**: Classic Apple dark grey (`#131314` / `#1E1F20`) with warm white accents (`#F5F5F7`) in Dark Mode, and crisp white-grey (`#F2F2F7` / `#FFFFFF`) with ink black accents (`#1C1C1E`) in Light Mode. Toggles keep native Apple green (`#30D158` / `#34C759`).
- **Bilingual UI (Chinese / English)**: Automatically follows system language or switches manually (`System / 简体中文 / English`) in Settings, persisted across restarts.
- **WYSIWYG Settings**:
  - **Appearance Thumbnails**: Three side-by-side mini UI preview cards (`Auto / Light / Dark`).
  - **Live Font Preview**: Two-line serif preview above the font size slider (14–26 pt) that scales in real time.
  - **Compact Engine & Voice Preview**: Inline `● Ready` badge next to the active engine and one-tap `Preview` button beside the voice picker.
- **Fluid Gestures**:
  - **Mini Player Bar**: Stays docked when paused; tap to expand full-screen reader; swipe left/right to dismiss and stop playback.
  - **Swipe to Delete**: Swipe left on any book in the library to remove it along with its reading progress.

### 2. Shared Rust Core & Paragraph-Level Reading

- **Single Source of Truth**: EPUB/TXT/HTML parsing, text cleaning, paragraph-level chunking (120–220 chars for natural prosody), book deduplication, progress & settings persistence all live in `crates/epub-core`, bridged via UniFFI to Swift & Kotlin.
- **Sandbox Path Auto-Healing**: Automatically repairs stored book paths across iOS app reinstalls/container UUID rotations so your library and progress stay intact.
- **Full-Page & Sentence Views**: Tap any paragraph to jump immediately, with lock-screen and headphone media controls.

### 3. Offline-First + Cloud/Local Server 3-Engine Architecture

- **Kokoro (Offline, Default)**: Bundled **Kokoro-82M v1.1** with 10 curated voices (8 Mandarin + 2 English) and **native zero-network Chinese + English mixed reading**:
  - **iOS (CoreML ANE)**: Runs via `FluidAudio` using the full-precision **fp32 vocoder (`KokoroVocoder_v2`)** + bit-exact audio bypass at 1.0×, 120k-word US-English IPA lexicon + OOV rule G2P fallback (zero skipped English words), and a **3-chunk background pre-synthesis window** for crisp, instant playback.
  - **Android (sherpa-onnx ARM64)**: Dynamically loads `libsherpa-onnx-c-api.so` + `libonnxruntime.so` via Rust C-API with trimmed 10-voice INT8 weights and R8-minified APK (**110 MB**).
- **System Voice**: Instant fallback to native `AVSpeechSynthesizer` / Android `TextToSpeech`.
- **Online API**: Supports **OpenAI-compatible (`/v1/audio/speech`)** and **Qwen DashScope TTS**, ready to connect to a local Apple Silicon Mac running `mlx-audio` + Qwen3-TTS or a GPU server running GPT-SoVITS.

---

## Platform Support

| Platform | Status | Offline TTS Engine | Details |
| :--- | :--- | :--- | :--- |
| **iOS** | ✅ Full Support | Kokoro-82M CoreML (fp32 Vocoder + Bilingual IPA) | iOS 17.0+, `UIBackgroundModes: audio`, ~**99 MB** IPA |
| **Android** | ✅ Full Support | Kokoro-82M INT8 (`sherpa-onnx` `arm64-v8a`) | Android 8.0+ (API 26), Snapdragon ARM64, ~**110 MB** APK |
| **macOS** | ✅ Supported | Kokoro-82M CoreML / System / Online API | Native SwiftUI split-view with `⌘O` import & menu playback controls |

---

## Architecture

```text
+------------------------------------------------------------------------+
|                Native Clients (SwiftUI / Jetpack Compose)              |
|  Library · FullPlayer · MiniPlayerBar · Settings (Monochrome + ZH/EN)  |
+------------------------------------+-----------------------------------+
                                     | UniFFI (Swift / Kotlin Bindings)
                                     v
+------------------------------------------------------------------------+
|                        Rust Core (epub-core)                           |
|  EPUB/TXT/HTML Parser · Paragraph Splitter · LocalStore · Audio DSP    |
+------------------------+---------------------------+-------------------+
                         |                           |
         Offline Mode    |                           | Online Mode
                         v                           v
      +-----------------------------------+   +---------------------------+
      | iOS: FluidAudio CoreML (ANE fp16) |   | OpenAI /v1/audio/speech   |
      |      + US-EN IPA Lexicon (99MB)   |   | Qwen DashScope TTS API    |
      | Android: sherpa-onnx INT8 (110MB) |   | (Mac mlx-audio / Qwen3 /  |
      +-----------------------------------+   |  GPT-SoVITS, etc.)        |
                                              +---------------------------+
```

---

## Build from Source

```bash
# 1. Run Rust core unit tests (7/7 passing)
cargo test -p epub-core

# 2. Fetch & prepare offline Kokoro models (excluded from Git)
python3 scripts/fetch-ios-kokoro-coreml.py
python3 scripts/trim-android-kokoro.py

# 3. Build & launch on booted iOS Simulator
./scripts/build-ios-sim.sh

# 4. Build unsigned iOS device IPA -> build/EpubListener-iOS.ipa
./scripts/build-ios-ipa.sh

# 5. Build Android ARM64 Release APK -> build/epub_listener_rust_snapdragon_arm64.apk
./scripts/build-android-apk.sh
```

---

## Privacy

- **100% Offline by Default**: Books, synthesized audio, and reading progress stay strictly in local device storage.
- **Online Mode**: Only sends the active text chunk to your configured API endpoint.
- **Zero Telemetry**: No analytics, ads, or third-party tracking SDKs.

---

## License

Open-source under the MIT License.
