# EPUB Listener v62 - 构建说明

## 构建状态

### ✅ 已完成

**Android APK** (135MB)
- 位置: `/Volumes/external/workplace/epub_listener_v62/epub_listener_v62.apk`
- 构建时间: 2026-12-02
- 版本: 1.0.0+62
- 支持格式: EPUB, TXT, MOBI, AZW, AZW3

### ⏳ 待完成

**iOS IPA** - 需要CocoaPods环境  
**macOS DMG** - 需要CocoaPods环境

---

## 环境要求

### 通用要求
- Flutter 3.50.1+
- Dart 3.14.0+

### Android 构建
- ✅ Android SDK 37.0.0
- ✅ Java 17
- ✅ 已完成

### iOS/macOS 构建
- Xcode 27.2+
- **CocoaPods** (关键依赖)
- Ruby 2.7+ (CocoaPods要求)

---

## 构建步骤

### 1. Android APK (已完成)

```bash
# 准备项目
cd ~/epub_listener_v62_build
flutter clean
flutter pub get

# 清理macOS元数据文件（external硬盘问题）
find . -name "._*" -type f -delete
dot_clean .

# 构建APK
flutter build apk --release

# 输出位置
# build/app/outputs/flutter-apk/app-release.apk
```

**已知问题**: External硬盘会创建`._`元数据文件，导致Android构建失败。解决方案是将项目复制到本地磁盘后构建。

---

### 2. iOS IPA (需要CocoaPods)

#### 安装CocoaPods

**方法A: 系统级安装（需要sudo）**
```bash
sudo gem install cocoapods
pod setup
```

**方法B: Homebrew安装（推荐）**
```bash
# 1. 安装新版Ruby（系统Ruby 2.6太旧）
brew install ruby

# 2. 添加到PATH
echo 'export PATH="/opt/homebrew/opt/ruby/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc

# 3. 安装CocoaPods
gem install cocoapods
pod setup
```

**方法C: rbenv管理多版本Ruby**
```bash
# 安装rbenv
brew install rbenv ruby-build

# 安装Ruby 3.3
rbenv install 3.3.0
rbenv global 3.3.0

# 安装CocoaPods
gem install cocoapods
```

#### 构建iOS IPA

```bash
cd ~/epub_listener_v62_build

# 安装iOS依赖
cd ios
pod install
cd ..

# 构建IPA（无签名）
flutter build ipa --no-codesign

# 输出位置
# build/ios/archive/Runner.xcarchive

# 导出IPA（手动）
# 在Xcode中打开Runner.xcarchive
# Product -> Archive -> Distribute App -> Ad Hoc / Development
```

**签名说明**: 
- 未签名的IPA无法直接安装到真机
- 需要使用开发者证书签名
- 或使用AltStore、Sideloadly等工具自签

---

### 3. macOS DMG

#### 构建macOS应用

```bash
cd ~/epub_listener_v62_build

# 安装macOS依赖
cd macos
pod install
cd ..

# 构建macOS应用
flutter build macos --release

# 输出位置
# build/macos/Build/Products/Release/epub_listener.app
```

#### 创建DMG安装包

**方法A: 使用create-dmg工具**
```bash
# 安装create-dmg
brew install create-dmg

# 创建DMG
create-dmg \
  --volname "EPUB Listener v62" \
  --volicon "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png" \
  --window-pos 200 120 \
  --window-size 800 400 \
  --icon-size 100 \
  --icon "epub_listener.app" 200 190 \
  --hide-extension "epub_listener.app" \
  --app-drop-link 600 185 \
  "epub_listener_v62.dmg" \
  "build/macos/Build/Products/Release/"
```

**方法B: 手动创建DMG**
```bash
# 1. 创建临时DMG
hdiutil create -size 300m -fs HFS+ -volname "EPUB Listener v62" temp.dmg

# 2. 挂载
hdiutil attach temp.dmg

# 3. 复制应用
cp -R build/macos/Build/Products/Release/epub_listener.app /Volumes/EPUB\ Listener\ v62/

# 4. 创建应用程序快捷方式
ln -s /Applications /Volumes/EPUB\ Listener\ v62/Applications

# 5. 卸载并压缩
hdiutil detach /Volumes/EPUB\ Listener\ v62
hdiutil convert temp.dmg -format UDZO -o epub_listener_v62.dmg
rm temp.dmg
```

---

## 当前遇到的问题

### 问题1: CocoaPods未安装
**状态**: 阻塞iOS和macOS构建  
**原因**: 系统Ruby版本2.6.10过旧，CocoaPods需要2.7+  
**解决**: 需要安装新版Ruby（见上文方法B或C）

### 问题2: Homebrew下载失败
**错误**: `No such file or directory @ rb_file_s_rename`  
**临时方案**: 
```bash
# 清理并重试
rm -rf ~/Library/Caches/Homebrew
brew update
brew install ruby
```

### 问题3: External硬盘元数据文件
**错误**: Android构建失败，AAPT错误  
**解决**: ✅ 已通过将项目复制到本地磁盘解决  

---

## 格式支持说明

### 当前版本支持
- ✅ EPUB (.epub) - 完整支持
- ✅ TXT (.txt) - 完整支持
- ✅ MOBI (.mobi, .azw, .azw3) - 完整支持
- ❌ PDF (.pdf) - 已移除（Android构建问题）

### PDF支持移除原因
`pdf_text` 包在Android平台依赖已废弃的jcenter仓库，导致Gradle构建失败。

**未来恢复方案**:
1. 寻找替代的PDF解析包
2. Fork pdf_text包并修复Android配置
3. 使用原生平台代码（Platform Channels）实现PDF解析

---

## 安装包说明

### Android APK
- **文件**: `epub_listener_v62.apk` (135MB)
- **安装**: 直接传输到Android设备安装
- **权限**: 需要"安装未知应用"权限
- **兼容**: Android 5.0+ (API 21+)

### iOS IPA (待构建)
- **签名**: 需要开发者证书或自签工具
- **兼容**: iOS 17.0+
- **安装**: AltStore / Sideloadly / Xcode

### macOS DMG (待构建)
- **签名**: 未公证，首次需右键打开
- **兼容**: macOS 11.0+
- **安装**: 拖拽到应用程序文件夹

---

## 下一步行动

### 立即可用
1. ✅ 使用Android APK在Android设备测试

### 需要完成
1. 在有sudo权限的Mac上安装CocoaPods
2. 构建iOS IPA并签名
3. 构建macOS应用并创建DMG

### 完整构建脚本
```bash
#!/bin/bash
# build_all.sh - 一键构建所有平台

set -e

echo "=== 准备环境 ==="
cd ~/epub_listener_v62_build
flutter clean
flutter pub get

echo "=== 清理元数据文件 ==="
find . -name "._*" -type f -delete
dot_clean .

echo "=== 构建Android APK ==="
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk ../epub_listener_v62.apk

echo "=== 安装iOS依赖 ==="
cd ios && pod install && cd ..

echo "=== 构建iOS IPA ==="
flutter build ipa --no-codesign

echo "=== 安装macOS依赖 ==="
cd macos && pod install && cd ..

echo "=== 构建macOS应用 ==="
flutter build macos --release

echo "=== 创建DMG ==="
create-dmg \
  --volname "EPUB Listener v62" \
  --window-pos 200 120 \
  --window-size 800 400 \
  --app-drop-link 600 185 \
  "../epub_listener_v62.dmg" \
  "build/macos/Build/Products/Release/"

echo "=== 构建完成 ==="
echo "Android APK: ../epub_listener_v62.apk"
echo "iOS Archive: build/ios/archive/Runner.xcarchive"
echo "macOS DMG: ../epub_listener_v62.dmg"
```

---

## 技术支持

### 相关文档
- Flutter构建文档: https://docs.flutter.dev/deployment
- CocoaPods安装: https://guides.cocoapods.org/using/getting-started.html
- Xcode代码签名: https://developer.apple.com/support/code-signing/

### 常见问题

**Q: Android APK安装失败？**
A: 在设置中允许"安装未知应用"权限

**Q: CocoaPods安装失败？**
A: 升级Ruby到2.7+版本（见上文方法）

**Q: macOS应用无法打开？**
A: 右键点击应用，选择"打开"，或在系统设置中允许

**Q: 为什么PDF支持被移除？**
A: pdf_text包Android构建问题，计划未来修复后恢复

---

**构建日期**: 2026-12-02  
**版本**: v62 (1.0.0+62)  
**构建者**: Claude (Anthropic AI)
