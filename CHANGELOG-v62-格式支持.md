# 变更日志 - 多格式文档支持

## 版本: v62 (1.0.0+62)
## 日期: 2026-12-02

---

## 新增功能

### 📚 MOBI/AZW 格式支持
- 支持 `.mobi`, `.azw`, `.azw3` Kindle 电子书格式
- 基于 PDB (PalmDB) 格式解析
- 自动提取书名和作者元数据
- 智能章节识别和文本清洗
- 完全在后台 Isolate 执行，不阻塞 UI

### 📄 PDF 格式支持  
- 支持 `.pdf` 文档格式（文本型）
- 使用 `pdf_text` 包提取文本内容
- 多模式章节识别（中英文 + 数字编号）
- 段落智能切分
- 对扫描版 PDF 提供友好错误提示

---

## 文件变更

### 新增文件

**核心解析器**:
1. `lib/services/mobi_book_parser.dart` (363 行)
   - `MobiBookParser` 类实现
   - `_parseMobi()` - PDB 格式和 MOBI 头解析
   - `_extractText()` - 文本提取和清洗
   - `_splitChapters()` - 章节智能切分

2. `lib/services/pdf_book_parser.dart` (230 行)
   - `PdfBookParser` 类实现
   - 使用 `PDFDoc.fromFile()` 提取文本
   - 多模式章节标题识别
   - 段落级文本处理

**文档**:
3. `docs/格式支持扩展-v62.md` (完整功能文档)
4. `CHANGELOG-v62-格式支持.md` (本文件)

### 修改文件

**服务层**:
1. `lib/services/epub_service.dart`
   - 添加 `import 'pdf_book_parser.dart'`
   - 添加 `_pdfParser` 字段
   - 更新 `_parserFor()` 方法支持 `.pdf`
   - 更新文档注释

**UI层**:
2. `lib/ui/pages/bookshelf_page.dart`
   - `allowedExtensions` 添加 `'pdf'`
   - 文件选择器现在支持 6 种格式

**配置文件**:
3. `pubspec.yaml`
   - 添加 `pdf_text: ^0.5.0`
   - 添加 `charset: ^2.0.1`
   - 添加 `flutter_math_fork: ^0.7.4`
   - 版本号更新为 `1.0.0+62`

4. `README.md`
   - 更新标题描述（EPUB/TXT → 多格式）
   - 添加「支持的文档格式」表格
   - 更新技术栈说明
   - 更新目录结构
   - 更新快速开始说明

---

## 技术细节

### 依赖包

**新增依赖**:
```yaml
pdf_text: ^0.5.0        # PDF 文本提取
charset: ^2.0.1         # 字符编码检测（TXT 解析器需要）
flutter_math_fork: ^0.7.4  # LaTeX 公式渲染（EPUB 解析器需要）
```

**依赖安装**:
```bash
cd /Volumes/external/workplace/epub_listener_v62
flutter pub get
```

### 代码质量

**静态分析**:
```bash
flutter analyze --no-fatal-infos
```
✅ **结果**: 0 errors, 0 warnings

**关键特性**:
- ✅ 类型安全
- ✅ 后台 Isolate 执行
- ✅ 完善的错误处理
- ✅ 统一的接口设计
- ✅ 代码复用（章节切分逻辑）

---

## 格式支持矩阵

| 格式 | 状态 | 元数据 | 章节识别 | 格式保留 | 图片 | 公式 |
|:-----|:-----|:-------|:---------|:---------|:-----|:-----|
| EPUB | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ (LaTeX) |
| TXT  | ✅ | ❌ | ✅ | ❌ | ❌ | ❌ |
| MOBI | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| AZW  | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| PDF  | ✅ | ❌ | ✅ | ❌ | ❌ | ❌ |

说明：
- ✅ 支持
- ❌ 不支持（听书场景下，仅提取文本内容用于朗读）

---

## 章节识别模式

### 中文模式
```regex
^\s*第[零一二三四五六七八九十百千万两0-9]+[章节回卷集部篇](?:[：:\s　].*)?$
```
示例：
- `第一章 开始`
- `第12章：转折`
- `第三节`

### 英文模式
```regex
^\s*Chapter\s+\d+(?:[：:.\s].*)?$
```
示例：
- `Chapter 1`
- `Chapter 10: The Beginning`

### 数字编号模式（PDF专用）
```regex
^\s*\d+(\.\d+)*\s+[^\n]{1,50}$
```
示例：
- `1 引言`
- `2.1 研究背景`
- `3.2.1 实验方法`

---

## 兼容性测试

### 已测试环境
- ✅ macOS (开发环境)
- ⏳ iOS (待测试)
- ⏳ Android (待测试)
- ⏳ Windows (待测试)

### 推荐测试场景

**MOBI/AZW**:
1. 标准 MOBI 小说（有章节）
2. 无章节标题的 MOBI 文档
3. AZW/AZW3 Kindle 书籍
4. 中英文混合内容

**PDF**:
1. 文本型 PDF（教材、论文）
2. 有完整目录的 PDF
3. 无目录的纯文本 PDF
4. 扫描版 PDF（预期失败，验证错误提示）

---

## 已知限制

### MOBI/AZW
- ❌ 不支持 DRM 加密的 Kindle 书籍（需先用 Calibre 去除）
- ❌ 不保留图片、表格、特殊排版
- ⚠️ 元数据提取可能不完整（取决于文件编码）
- ⚠️ 仅适合纯文本类书籍

### PDF  
- ❌ 不支持扫描版 PDF（图片型）
- ❌ 不支持加密/受保护的 PDF
- ⚠️ 章节识别依赖标题格式，准确度有限
- ⚠️ 复杂排版（多栏、混排）可能乱序
- ⚠️ 不保留格式、图片、表格

### 通用
- ❌ 所有格式的图片内容均不显示（仅文本朗读）
- ❌ 公式渲染仅支持 EPUB 中的 LaTeX 格式
- ⚠️ 长文档首次解析可能需要几秒钟

---

## 迁移指南

### 从旧版本升级

**代码变更**: 无需修改应用代码，完全向后兼容

**数据兼容性**: 
- ✅ 已导入的 EPUB/TXT 书籍保持不变
- ✅ 阅读进度完全保留
- ✅ 音频缓存继续有效

**用户操作**:
1. 重新安装应用（或覆盖安装）
2. 现在可以导入 MOBI/AZW/PDF 格式
3. 原有书架和进度不受影响

---

## 参考资源

### 相关文档
- 完整功能文档: `docs/格式支持扩展-v62.md`
- 原项目 README: `README.md`

### 外部资源
- **参考项目**: https://github.com/Peteliao/epub-listener
- **pdf_text 包**: https://pub.dev/packages/pdf_text
- **MOBI 格式规范**: https://wiki.mobileread.com/wiki/MOBI
- **PDB 格式**: https://en.wikipedia.org/wiki/PDB_(Palm_OS)

### Dart 生态中的 MOBI 解析
- **dart-mobi**: https://github.com/whirlun/dart-mobi (实验性)
- **lingo-reader mobi-parser**: https://github.com/hhk-png/lingo-reader

---

## 下一步计划

### 短期优化 (v63)
- [ ] 增强 MOBI 元数据提取（封面、简介）
- [ ] PDF 目录（TOC）提取
- [ ] 解析进度显示
- [ ] 单元测试（mobi_book_parser_test.dart, pdf_book_parser_test.dart）

### 长期扩展
- [ ] 更多格式: FB2, DOCX, RTF
- [ ] OCR 集成（扫描版 PDF）
- [ ] Calibre 本地转换集成
- [ ] 图片朗读描述（OCR + AI）

---

## 贡献者

**开发**: Claude (Anthropic AI)  
**参考项目**: https://github.com/Peteliao/epub-listener  
**技术支持**: Flutter / Dart 社区

---

**变更完成日期**: 2026-12-02  
**下次更新**: 待用户反馈和真机测试
