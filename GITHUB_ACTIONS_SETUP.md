# iOS/macOS 构建配置指南

## 当前环境状态

❌ **此Mac环境无法构建iOS/macOS**

**原因**:
- 系统Ruby 2.6.10（CocoaPods需要3.1+）
- Homebrew权限问题（无法安装新Ruby）
- 无sudo权限（无法系统级安装）

---

## ✅ 推荐方案：GitHub Actions自动构建

### 第1步：初始化Git仓库

```bash
cd /Volumes/external/workplace/epub_listener_v62

# 初始化git
git init

# 添加所有文件
git add .

# 首次提交
git commit -m "Initial commit: EPUB Listener v62 with MOBI support

- Added complete MOBI/AZW/AZW3 format parser
- Support for intelligent chapter detection
- Android APK build ready
- Multi-platform build workflow configured

Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>"
```

### 第2步：在GitHub创建仓库

```bash
# 创建仓库（在GitHub网页）
# 名称：epub_listener_v62
# 描述：Cross-platform EPUB/TXT/MOBI audiobook reader
# 可见性：Public 或 Private

# 添加远程仓库
git remote add origin https://github.com/YOUR_USERNAME/epub_listener_v62.git

# 推送代码
git branch -M main
git push -u origin main
```

### 第3步：启用GitHub Actions

1. 进入仓库 → Settings → Actions → General
2. 确保 "Actions permissions" 设为 "Allow all actions"
3. Push代码后，Actions会自动触发

### 第4步：获取构建产物

```
Actions标签页 → 选择最新的workflow run
下载artifacts：
- ios-ipa (iOS IPA文件)
- macos-dmg (macOS DMG文件)
```

---

## 📋 构建时间预估

| 平台 | 构建时间 |
|:-----|:--------|
| iOS IPA | ~20-30 分钟 |
| macOS DMG | ~20-30 分钟 |

---

## 🔧 配置文件说明

### `.github/workflows/build.yml`

**工作流触发条件**:
```yaml
on:
  push:
    branches: [ main ]      # Push到main分支时触发
  workflow_dispatch:        # 手动触发
```

**运行环境**:
```yaml
runs-on: macos-latest       # GitHub提供的最新macOS
```

**构建步骤**:
1. 检出代码
2. 安装Flutter 3.50.1
3. 获取Dart依赖
4. 安装iOS/macOS依赖（pod install）
5. 构建IPA/DMG
6. 上传产物

---

## 📥 本地测试iOS构建

如果之后在其他Mac上运行本地构建：

```bash
# 1. 克隆仓库
git clone https://github.com/YOUR_USERNAME/epub_listener_v62.git
cd epub_listener_v62

# 2. 确保Ruby 3.0+
ruby -v

# 3. 安装CocoaPods
gem install cocoapods

# 4. 获取依赖
flutter pub get

# 5. iOS构建
cd ios && pod install && cd ..
flutter build ipa --no-codesign

# 6. macOS构建
cd macos && pod install && cd ..
flutter build macos --release
```

---

## 🔐 GitHub设置检查清单

- [ ] 仓库已创建
- [ ] `.github/workflows/build.yml` 已提交
- [ ] Actions权限已启用
- [ ] Workflow已成功运行
- [ ] 下载了IPA和DMG文件

---

## 🎯 下一步

### 立即可做
1. ✅ 测试Android APK（已完成）
2. 📤 推送代码到GitHub
3. 🤖 GitHub Actions自动构建iOS/macOS

### 后续工作
- 在获得新Mac后本地构建测试
- 恢复PDF支持（待依赖修复）
- 发布到应用商店

---

## 💡 常见问题

**Q: GitHub Actions需要付费吗？**
A: 免费账户每月2000分钟/月，足够日常构建

**Q: 多久能完成构建？**
A: 通常30-60分钟（包括依赖下载）

**Q: 能否跳过某个平台？**
A: 可以，编辑`.github/workflows/build.yml`注释掉相应job

**Q: IPA如何安装到真机？**
A: 需要签名后用Testflight或AltStore安装

---

**配置日期**: 2026-12-02  
**状态**: GitHub Actions方案推荐 ✅  
**成本**: 免费（GitHub Actions包含时间）
