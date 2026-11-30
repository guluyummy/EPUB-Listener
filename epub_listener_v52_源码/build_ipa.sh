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
echo -e "${YELLOW}⚠️  当前 Bundle ID: com.example.epubListener（分发前请修改）${NC}"
