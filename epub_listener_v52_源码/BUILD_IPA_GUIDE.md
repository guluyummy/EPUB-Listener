# iOS IPA 构建指南

## 📋 前置要求

### 必需工具
- ✅ **Xcode 27.2** - 已安装
- ✅ **Flutter 3.50.1** - 已安装 (`/Users/qianyian/flutter/bin/flutter`)
- ❌ **CocoaPods** - 需要安装

### 检查命令
```bash
xcodebuild -version
/Users/qianyian/flutter/bin/flutter --version
pod --version  # 当前未安装
```

---

## 🔧 安装 CocoaPods

### 方法 1: 使用系统 Ruby（推荐）
```bash
sudo gem install cocoapods
```

### 方法 2: 使用 Homebrew
```bash
brew install cocoapods
```

### 验证安装
```bash
pod --version
# 应输出版本号，例如: 1.14.3
```

---

## 🚀 构建步骤

### 第一步: 安装依赖
```bash
cd /Users/qianyian/Documents/workplace/epub_listener_v52_源码

# 安装 Flutter 依赖
/Users/qianyian/flutter/bin/flutter pub get

# 安装 iOS 原生依赖
cd ios
pod install
cd ..
```

### 第二步: 构建未签名 Release 包

#### 选项 A: 使用 Flutter 命令（简单）
```bash
/Users/qianyian/flutter/bin/flutter build ios --release --no-codesign
```

构建成功后，`.app` 文件位于:
```
build/ios/iphoneos/Runner.app
```

#### 选项 B: 使用 Xcode 命令行（完整控制）
```bash
cd ios
xcodebuild clean \
  -workspace Runner.xcworkspace \
  -scheme Runner \
  -configuration Release

xcodebuild archive \
  -workspace Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -archivePath build/Runner.xcarchive \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO
```

构建成功后，`.xcarchive` 文件位于:
```
ios/build/Runner.xcarchive
```

### 第三步: 打包成 IPA

#### 从 .app 打包
```bash
cd build/ios/iphoneos

# 创建 Payload 目录结构
mkdir -p Payload
cp -r Runner.app Payload/

# 压缩成 IPA
zip -r ../../../听书_v53_unsigned.ipa Payload

# 清理临时文件
rm -rf Payload

# IPA 位置
ls -lh ../../../听书_v53_unsigned.ipa
```

#### 从 .xcarchive 打包
```bash
cd ios/build

# 提取 .app
cp -r Runner.xcarchive/Products/Applications/Runner.app .

# 创建 Payload
mkdir -p Payload
mv Runner.app Payload/

# 压缩
zip -r ../../听书_v53_unsigned.ipa Payload

# 清理
rm -rf Payload

# IPA 位置
ls -lh ../../听书_v53_unsigned.ipa
```

---

## 📦 一键构建脚本

创建 `build_ipa.sh`:

```bash
#!/bin/bash
set -e

echo "🚀 开始构建 EPUB Listener v53 IPA"

# 颜色定义
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 检查 CocoaPods
if ! command -v pod &> /dev/null; then
    echo -e "${RED}❌ CocoaPods 未安装${NC}"
    echo "请运行: sudo gem install cocoapods"
    exit 1
fi

# 检查 Flutter
FLUTTER_PATH="/Users/qianyian/flutter/bin/flutter"
if [ ! -f "$FLUTTER_PATH" ]; then
    echo -e "${RED}❌ Flutter 未找到${NC}"
    exit 1
fi

echo -e "${GREEN}✅ 环境检查通过${NC}"

# 1. 清理旧构建
echo -e "${YELLOW}🧹 清理旧构建...${NC}"
rm -rf build/ios
rm -rf ios/build
rm -f 听书_v*.ipa

# 2. 安装依赖
echo -e "${YELLOW}📦 安装 Flutter 依赖...${NC}"
$FLUTTER_PATH pub get

echo -e "${YELLOW}📦 安装 iOS 依赖...${NC}"
cd ios
pod install
cd ..

# 3. 构建
echo -e "${YELLOW}🔨 构建 iOS Release 包...${NC}"
$FLUTTER_PATH build ios --release --no-codesign

# 4. 打包 IPA
echo -e "${YELLOW}📦 打包 IPA...${NC}"
cd build/ios/iphoneos
mkdir -p Payload
cp -r Runner.app Payload/
zip -r -q ../../../听书_v53_unsigned.ipa Payload
rm -rf Payload
cd ../../..

# 5. 完成
IPA_PATH="听书_v53_unsigned.ipa"
IPA_SIZE=$(ls -lh "$IPA_PATH" | awk '{print $5}')

echo -e "${GREEN}✅ 构建成功！${NC}"
echo -e "📱 IPA 文件: ${GREEN}$IPA_PATH${NC}"
echo -e "📏 文件大小: ${GREEN}$IPA_SIZE${NC}"
echo ""
echo -e "${YELLOW}⚠️  注意: 这是未签名的 IPA，需要签名后才能安装到设备${NC}"
```

### 使用脚本
```bash
chmod +x build_ipa.sh
./build_ipa.sh
```

---

## ⚠️ 常见问题

### 问题 1: CocoaPods 安装失败
```bash
# 错误: You don't have write permissions
sudo gem install cocoapods

# 或使用 Homebrew
brew install cocoapods
```

### 问题 2: pod install 卡住
```bash
# 更新 CocoaPods 仓库
pod repo update

# 或使用国内镜像
# 编辑 ios/Podfile，在顶部添加:
# source 'https://mirrors.tuna.tsinghua.edu.cn/git/CocoaPods/Specs.git'
```

### 问题 3: Module 'xxx' not found
```bash
# 重新安装 pods
cd ios
rm -rf Pods
rm Podfile.lock
pod install
cd ..
```

### 问题 4: 构建时间过长
原因: 项目包含大量 TTS 模型文件（约 300+ MB）

优化:
- 首次构建需要完整复制资源文件，耐心等待
- 增量构建会快很多
- 可考虑将模型文件改为首次启动时下载

### 问题 5: 未签名 IPA 无法安装
未签名的 IPA 无法直接安装到 iOS 设备。需要:

**选项 A: 使用 Apple Developer 账户签名**
```bash
# 需要配置:
# 1. Apple Developer Team ID
# 2. Provisioning Profile
# 3. Bundle Identifier (改为你的)
```

**选项 B: 使用第三方签名工具**
- AltStore (需要免费 Apple ID)
- Sideloadly
- iOS App Signer

**选项 C: 企业签名**
- 需要 Apple Enterprise 账户 ($299/年)

---

## 📱 安装方法

### 方法 1: 使用 Xcode 安装
```bash
# 连接设备
# 在 Xcode 中: Window > Devices and Simulators
# 拖拽 .app 文件到设备
```

### 方法 2: 使用 ios-deploy
```bash
# 安装工具
npm install -g ios-deploy

# 安装 app
ios-deploy --bundle build/ios/iphoneos/Runner.app
```

### 方法 3: 使用 libimobiledevice
```bash
# 安装工具
brew install libimobiledevice ideviceinstaller

# 安装 app
ideviceinstaller -i 听书_v53_unsigned.ipa
```

---

## 🎯 下一步

### 配置签名（生产环境）

1. **注册 Apple Developer 账户**
   - 访问: https://developer.apple.com
   - 个人账户: $99/年
   - 企业账户: $299/年

2. **创建 App ID**
   ```
   Bundle ID: com.yourcompany.epublistener
   Name: EPUB Listener
   ```

3. **生成证书和配置文件**
   - 在 Xcode 中: Preferences > Accounts
   - 添加 Apple ID
   - 下载 Development/Distribution 证书

4. **配置项目签名**
   ```bash
   # 编辑 ios/Runner.xcodeproj/project.pbxproj
   # 修改 PRODUCT_BUNDLE_IDENTIFIER
   # 修改 DEVELOPMENT_TEAM
   ```

5. **构建签名版本**
   ```bash
   flutter build ios --release
   
   # 或在 Xcode 中
   # Product > Archive
   # Distribute App > Ad Hoc / App Store
   ```

---

## 📊 预期构建时间

| 步骤 | 首次构建 | 增量构建 |
|------|---------|---------|
| pod install | 2-5 分钟 | 10 秒 |
| Flutter 构建 | 5-10 分钟 | 1-3 分钟 |
| 打包 IPA | 30 秒 | 30 秒 |
| **总计** | **约 10-15 分钟** | **约 2-4 分钟** |

---

## 🔍 验证 IPA

### 检查 IPA 结构
```bash
unzip -l 听书_v53_unsigned.ipa | head -20
```

应该看到:
```
Payload/
Payload/Runner.app/
Payload/Runner.app/Runner
Payload/Runner.app/Info.plist
Payload/Runner.app/Assets.car
...
```

### 查看 Info.plist
```bash
unzip -p 听书_v53_unsigned.ipa Payload/Runner.app/Info.plist | plutil -p -
```

应该显示:
```
{
  "CFBundleDisplayName" => "听书"
  "CFBundleIdentifier" => "com.example.epubListener"
  "CFBundleShortVersionString" => "1.0.0"
  "CFBundleVersion" => "53"
  ...
}
```

---

**更新时间:** 2026-11-30  
**当前版本:** v53 (1.0.0+53)  
**项目路径:** /Users/qianyian/Documents/workplace/epub_listener_v52_源码
