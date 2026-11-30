# macOS 迁移说明

本工程已完成 **Windows → macOS 源码层适配**，剩下的工作需要在 Mac 上完成。

## 已完成（无需在 Mac 重做）

| 项目 | 改动 |
|---|---|
| `macos/` 平台脚手架 | 已用 `flutter create --platforms=macos .` 生成（Flutter 3.50.1） |
| Bundle ID | `com.epub_listener.desktop`（`macos/Runner/Configs/AppInfo.xcconfig`） |
| `lib/services/ort_ffi.dart` | macOS 动态库加载路径已适配（见下） |
| `pubspec.yaml` | 已移除 `just_audio_windows`（Dart 代码零引用） |
| `analysis_options.yaml` | Flutter 标准配置，已排除各平台生成目录 |
| 静态分析 | `flutter analyze` 全工程通过（No issues found） |

### `ort_ffi.dart` 改动说明

- 新增 `_openCLibrary()`：Windows 从 `ucrtbase.dll` 查 `malloc/free`，其他平台用 `DynamicLibrary.process()`。
- `_openOrtDylib()` 的 macOS 分支改为按顺序查找：
  1. `libraryDir/libonnxruntime.dylib`
  2. `<exe>/../Frameworks/libonnxruntime.dylib`
  3. `<exe>/libonnxruntime.dylib`
  4. `<exe>/../Frameworks/sherpa_onnx_macos/sherpa-onnx.xcframework/macos-arm64_x86_64/libsherpa-onnx-c-api.dylib`
  5. 兜底 `DynamicLibrary.process()`

  **重要**：sherpa_onnx 官方 macOS 包把 ONNX Runtime **静态链接**进 `libsherpa-onnx-c-api.dylib`，不提供独立的 `libonnxruntime.dylib`。只要 sherpa_onnx 已初始化，ORT 符号就随 dylib 进入进程，`process()` 兜底即可工作。

## 在 Mac 上要做的事

### 1. 装环境

```bash
# Xcode（App Store 或 xcode-select --install）
xcode-select --install

# CMake
brew install cmake

# Flutter SDK（建议 3.50.x，与本工程一致）
# 若用本机 Windows 的 Flutter 目录，直接拷贝过去即可
flutter --version
```

### 2. 获取 sherpa-onnx macOS 原生库

**注意**：`sherpa_onnx_macos` pub 包**不含**编译好的 dylib（README 明确说明 dylib 由 GitHub Actions 在 release 时生成）。`flutter pub get` 之后需要手动补：

**方式 A（推荐，省事）**：从 GitHub release 下载官方预编译通用二进制
- 打开 <https://github.com/k2-fsa/sherpa-onnx/releases>
- 下载 macOS 版 `sherpa-onnx-*.tar.bz2`（含 `libsherpa-onnx-c-api.dylib` 通用二进制）
- 解压到：`~/.pub-cache/hosted/pub.dev/sherpa_onnx_macos-2.0.3/macos/sherpa_onnx_macos/sherpa-onnx.xcframework/macos-arm64_x86_64/`

**方式 B（自己编译，可控）**：

```bash
git clone https://github.com/k2-fsa/sherpa-onnx
cd sherpa-onnx && mkdir build && cd build
cmake -DCMAKE_INSTALL_PREFIX=./install \
      -DBUILD_SHARED_LIBS=ON \
      -DCMAKE_OSX_ARCHITECTURES="x86_64;arm64" ..
make install
cp -v ../../build/install/lib/lib* \
   ../sherpa-onnx/flutter/sherpa_onnx_macos/macos/sherpa_onnx_macos/
```

编译后确认 dylib 是通用二进制：

```bash
lipo -info libsherpa-onnx-c-api.dylib
# 期望：Architectures in the fat file: ... are: x86_64 arm64
```

### 3. 拉依赖并编译

```bash
cd <工程目录>
flutter pub get
flutter build macos --release
```

产物在 `build/macos/Build/Products/Release/epub_listener.app`。

### 4. 运行与签名

- 本机自用：`open build/macos/Build/Products/Release/epub_listener.app`
- 若 Gatekeeper 拦截：`xattr -cr build/macos/Build/Products/Release/epub_listener.app`
- 分发他人：需要 Apple Developer 账号（¥688/年），在 Xcode 里配 Developer ID 签名 + 公证（notarization）。

## 平台差异提醒

- `lib/utils/windows_cpu_affinity.dart`：已有 `Platform.isWindows` 守卫，macOS 自动跳过（Mac 上没有 P-Core/E-Core 亲和性 API）。
- `lib/services/bundled_model_service.dart`：Windows 特判 `%LOCALAPPDATA%`，macOS 走 `path_provider` 的 Application Support 目录。
- `audio_service` 的 Android 通知配置在 macOS 被忽略，无害。
- 模型资源在 `assets/models/matcha/`，首次启动会复制到 App 私有目录，跨平台逻辑一致。
