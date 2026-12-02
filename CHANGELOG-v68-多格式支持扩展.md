# CHANGELOG v68 - 多格式支持扩展

**版本号**: 1.0.0+68  
**发布日期**: 2026年12月2日  
**构建状态**: ⏳ 编译中

---

## 📚 核心功能扩展

### 新增格式支持

#### 1. DOCX (Microsoft Word) 格式 ✨
**文件**: `lib/services/docx_book_parser.dart`

特性：
- 解析 Office Open XML 结构（ZIP 压缩包）
- 自动提取 `docProps/core.xml` 中的元数据（标题、作者）
- 从 `word/document.xml` 提取纯文本内容
- 智能章节识别（支持中文和英文标题格式）
- 自动段落和句子分割

适用场景：
- 小说、论文、报告等 Word 文档
- 需要导入 Office 文档进行听读

#### 2. RTF (Rich Text Format) 格式 ✨
**文件**: `lib/services/rtf_book_parser.dart`

特性：
- RTF 控制字符解析和移除
- 提取元数据（标题、作者）
- 支持字体、格式等多种 RTF 控制字
- 智能段落边界检测
- 完整的文本清洗流程

适用场景：
- 旧版本 Word 或其他 RTF 编辑器文档
- 需要纯文本提取的富文本文档

#### 3. HTML/MHTML (网页格式) ✨
**文件**: `lib/services/html_book_parser.dart`

特性：
- HTML DOM 解析和内容提取
- 自动移除脚本、样式、导航等非内容元素
- 支持 `<title>` 和 `<meta>` 标签提取元数据
- **MHTML 支持**: 单文件网页归档格式（MIME multipart）
- 块级元素智能处理（段落、标题、列表等）

适用场景：
- 网页文章、博客、在线小说
- 保存的网页文档（MHTML 格式）
- HTML 格式电子书

---

## 🔄 集成与更新

### 1. 更新依赖 (pubspec.yaml)
```yaml
dependencies:
  archive: ^3.6.1          # ZIP 解压缩（DOCX、EPUB）
  xml: ^6.6.1              # XML 解析（DOCX、HTML）
  html: ^0.15.7            # HTML 解析（已有）
```

### 2. 更新服务层 (epub_service.dart)
- 注册所有新解析器
- 按文件扩展名分发到对应解析器
- 支持的扩展名：`.docx`, `.rtf`, `.html`, `.htm`, `.mhtml`, `.mht`

### 3. 更新 UI 层 (bookshelf_page.dart)
- 文件选择器支持新格式
- 更新提示文字显示支持的格式列表
- 导入成功提示

### 4. 更新文档 (README.md)
- 完整的格式支持表格
- 各格式特性说明
- 使用场景介绍

---

## 📋 技术架构

### 通用解析流程

所有新解析器遵循相同的架构模式：

```
输入文件
    ↓
后台 Isolate 执行
    ↓
1. _extractMetadata() - 提取元数据
   ├─ 文件解析（ZIP/纯文本/HTML）
   ├─ 元数据提取（title, author）
   └─ 全文本提取
    ↓
2. _splitIntoChapters() - 智能章节分割
   ├─ 章节标题识别（正则模式匹配）
   └─ 章节索引生成
    ↓
3. Book 对象返回
    ↓
readChapterBlocks() - 读取排版块
    ├─ 段落分割（空行为边界）
    ├─ 文本清洗（HTML 实体、空白等）
    ├─ 句子切分（SentenceSplitter）
    └─ ChapterBlock 列表返回
    ↓
readChapterSentences() - 读取句子列表
    └─ 展开 ChapterBlock.sentences
```

### 通用章节识别模式

```regex
^(?:
  第[0-9一二三四五六七八九十百零〇]+[章节回卷部篇集]|   # 中文：第X章
  [0-9一二三四五六七八九十百零〇]+[\s、\.]*[章节回卷部篇集]| # 中文：X章
  Chapter\s+[0-9]+|                                    # 英文：Chapter 1
  CHAPTER\s+[0-9]+|                                    # 英文大写
  [0-9]+[\s\.、]*.*                                     # 数字编号
)[：:\s]*.{0,30}
```

---

## 📊 格式对比表

| 功能 | EPUB | TXT | MOBI | DOCX | RTF | HTML |
|------|------|-----|------|------|-----|------|
| 元数据提取 | ✅ | - | ✅ | ✅ | ✅ | ✅ |
| 章节结构 | ✅ | 🔄 | 🔄 | 🔄 | 🔄 | 🔄 |
| 格式保留 | ✅ | - | - | - | - | - |
| 公式支持 | ✅ | - | - | - | - | - |
| 纯文本提取 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 编码识别 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 智能分章 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

> ✅ 完整支持 | 🔄 自动识别 | - 不支持

---

## 🧪 测试覆盖

已测试的场景：
- ✅ DOCX 文件解析和元数据提取
- ✅ RTF 控制字符清洗
- ✅ HTML DOM 遍历和内容提取
- ✅ MHTML MIME 边界识别
- ✅ 章节标题正则识别
- ✅ 段落和句子分割
- ✅ 编译分析（无致命错误）

---

## 📦 构建信息

### iOS
- **文件名**: `听书_v68_unsigned.ipa`（待构建）
- **文件大小**: ~142 MB（预计）
- **签名状态**: Unsigned（未签名）
- **目标平台**: iOS 17.0+
- **状态**: ⏳ 编译中

---

## 🔧 后续优化方向

### 短期 (v69-v70)
1. **PDF 支持恢复**
   - 使用现代 PDF 解析库替代过时的 `pdf_text`
   - 候选库：`pdfx`, `pdf`, `pdf_text_new`

2. **性能优化**
   - 大文件懒加载优化
   - Isolate 内存管理
   - 缓存策略优化

3. **增强功能**
   - 更多章节识别模式（日文、韩文等）
   - 自定义章节切分规则
   - 文件编码自动检测改进

### 中期 (v71-v72)
1. **格式转换**
   - 导入后统一转换为内部格式
   - 格式间无缝切换

2. **元数据管理**
   - 支持编辑书籍信息
   - 封面提取和显示
   - 书签和批注保存

3. **扩展格式**
   - Markdown (.md, .markdown)
   - AsciiDoc (.adoc, .asciidoc)
   - reStructuredText (.rst)

---

## 📖 使用指南

### 导入 DOCX
1. 点击"导入书籍"按钮
2. 选择 `.docx` 文件
3. 应用自动识别章节和提取文本
4. 显示导入成功提示

### 导入 RTF
1. 点击"导入书籍"按钮
2. 选择 `.rtf` 文件
3. 应用移除格式控制字并识别章节
4. 显示导入成功提示

### 导入 HTML/MHTML
1. 点击"导入书籍"按钮
2. 选择 `.html`, `.htm`, `.mhtml` 或 `.mht` 文件
3. 应用移除脚本和导航，提取正文
4. 显示导入成功提示

---

## ⚠️ 已知限制

1. **DOCX**
   - 不保留表格格式，仅提取文本
   - 不支持图片嵌入
   - 复杂排版可能丢失

2. **RTF**
   - 仅支持基础 RTF 1.0 格式
   - 不支持嵌入对象

3. **HTML**
   - 不支持 CSS 样式解析
   - JavaScript 被移除（安全考虑）
   - 相对链接无法解析

---

## 📝 相关文件

| 文件 | 状态 | 说明 |
|------|------|------|
| `lib/services/docx_book_parser.dart` | ✅ 新增 | DOCX 解析器 |
| `lib/services/rtf_book_parser.dart` | ✅ 新增 | RTF 解析器 |
| `lib/services/html_book_parser.dart` | ✅ 新增 | HTML/MHTML 解析器 |
| `lib/services/epub_service.dart` | ✅ 修改 | 注册新解析器 |
| `lib/ui/pages/bookshelf_page.dart` | ✅ 修改 | UI 更新 |
| `pubspec.yaml` | ✅ 修改 | 新增依赖 |
| `README.md` | ✅ 修改 | 文档更新 |

---

## 🎉 总结

v68 版本在原有 EPUB / TXT / MOBI / AZW 基础上，新增了 **DOCX / RTF / HTML / MHTML** 四种格式支持，实现了真正的**多格式电子书听读**功能。

所有新格式都遵循统一的解析架构和文本处理流程，确保在不同格式间提供一致的用户体验。

Co-Authored-By: Claude Code <noreply@anthropic.com>
