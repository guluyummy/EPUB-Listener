import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'text_processing.dart';

/// DOCX 文档元数据
class _DocxMetadata {
  const _DocxMetadata({
    required this.title,
    required this.author,
    required this.fullText,
  });

  final String title;
  final String author;
  final String fullText;
}

/// Microsoft Word DOCX 文档解析器。
///
/// 实现说明：
/// - DOCX 是基于 Office Open XML 的 ZIP 压缩包
/// - 解析 word/document.xml 提取文本内容
/// - 解析 docProps/core.xml 提取元数据（标题、作者）
/// - 自动识别章节标题并分章
/// - 适合纯文本阅读场景
class DocxBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    debugPrint('[DOCX] 开始解析: $filePath');
    final Book book = await Isolate.run(() => _parseInIsolate(filePath));
    debugPrint('[DOCX] 解析完成: ${book.title}, 章节数=${book.chapters.length}');
    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[DOCX] 读取章节: ${chapter.index} - ${chapter.title}');
    final List<ChapterBlock> blocks = await Isolate.run(
      () => _readChapterBlocksInIsolate(
        filePath: filePath,
        chapter: chapter,
      ),
    );
    debugPrint('[DOCX] 章节读取完成: ${blocks.length} 块');
    return blocks;
  }

  @override
  Future<List<String>> readChapterSentences({
    required String filePath,
    required Chapter chapter,
  }) async {
    final List<ChapterBlock> blocks = await readChapterBlocks(
      filePath: filePath,
      chapter: chapter,
    );
    return blocks
        .expand((ChapterBlock b) => b.sentences)
        .toList(growable: false);
  }

  static Future<Book> _parseInIsolate(String filePath) async {
    final _DocxMetadata metadata = await _extractMetadata(filePath);
    final List<Chapter> chapters = _splitIntoChapters(
      fullText: metadata.fullText,
      title: metadata.title,
    );

    return Book(
      id: p.basenameWithoutExtension(filePath),
      filePath: filePath,
      title: metadata.title,
      author: metadata.author,
      chapters: chapters,
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 从 DOCX 文件中提取元数据和文本内容
  static Future<_DocxMetadata> _extractMetadata(String filePath) async {
    final File file = File(filePath);
    final List<int> bytes = await file.readAsBytes();
    final Archive archive = ZipDecoder().decodeBytes(bytes);

    String title = p.basenameWithoutExtension(filePath);
    String author = '未知作者';
    String fullText = '';

    // 1. 提取元数据（docProps/core.xml）
    try {
      final ArchiveFile? coreXmlFile = archive.findFile('docProps/core.xml');
      if (coreXmlFile != null) {
        final String coreXmlContent = utf8.decode(coreXmlFile.content as List<int>);
        final XmlDocument coreDoc = XmlDocument.parse(coreXmlContent);

        // 提取标题
        final XmlElement? titleElement = coreDoc.findAllElements('dc:title').firstOrNull;
        if (titleElement != null && titleElement.innerText.trim().isNotEmpty) {
          title = titleElement.innerText.trim();
        }

        // 提取作者
        final XmlElement? creatorElement = coreDoc.findAllElements('dc:creator').firstOrNull;
        if (creatorElement != null && creatorElement.innerText.trim().isNotEmpty) {
          author = creatorElement.innerText.trim();
        }
      }
    } catch (e) {
      debugPrint('[DOCX] 元数据提取失败: $e');
    }

    // 2. 提取文本内容（word/document.xml）
    try {
      final ArchiveFile? documentXmlFile = archive.findFile('word/document.xml');
      if (documentXmlFile != null) {
        final String documentXmlContent = utf8.decode(documentXmlFile.content as List<int>);
        final XmlDocument document = XmlDocument.parse(documentXmlContent);

        // 提取所有段落文本（<w:t> 标签）
        final Iterable<XmlElement> textElements = document.findAllElements('w:t');
        final StringBuffer buffer = StringBuffer();

        for (final XmlElement textElement in textElements) {
          final String text = textElement.innerText;
          if (text.isNotEmpty) {
            buffer.write(text);
            // 检查是否需要添加换行（段落结束）
            final XmlElement? paragraph = textElement.ancestors.firstWhere(
              (XmlNode node) => node is XmlElement && node.name.local == 'p',
              orElse: () => textElement,
            ) as XmlElement?;
            if (paragraph != null && paragraph.name.local == 'p') {
              buffer.write('\n');
            }
          }
        }

        fullText = buffer.toString().trim();
      }
    } catch (e) {
      debugPrint('[DOCX] 文本提取失败: $e');
      throw Exception('DOCX 文档内容提取失败: $e');
    }

    if (fullText.isEmpty) {
      throw Exception('DOCX 文档为空或无法提取文本内容');
    }

    return _DocxMetadata(
      title: title,
      author: author,
      fullText: fullText,
    );
  }

  /// 将全文本切分成章节（使用智能章节识别）
  static List<Chapter> _splitIntoChapters({
    required String fullText,
    required String title,
  }) {
    // 使用 TextProcessing 的章节识别逻辑
    final List<String> lines = fullText.split('\n');
    final List<_ChapterSlice> slices = <_ChapterSlice>[];

    // 章节标题正则（支持中英文）
    final RegExp chapterPattern = RegExp(
      r'^(?:'
      r'第[0-9一二三四五六七八九十百零〇]+[章节回卷部篇集]|'  // 中文：第X章
      r'[0-9一二三四五六七八九十百零〇]+[\s、\.]*[章节回卷部篇集]|'  // 中文：X章
      r'Chapter\s+[0-9]+|'  // 英文：Chapter 1
      r'CHAPTER\s+[0-9]+|'  // 英文大写
      r'[0-9]+[\s\.、]*.*'  // 数字编号
      r')[：:\s]*.{0,30}',
      caseSensitive: false,
    );

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();
      if (line.isEmpty) continue;

      if (chapterPattern.hasMatch(line) && line.length < 50) {
        // 找到章节标题
        if (slices.isNotEmpty) {
          slices.last.endLine = i - 1;
        }
        slices.add(_ChapterSlice(
          title: line,
          startLine: i,
          endLine: lines.length - 1,
        ));
      }
    }

    // 如果没有识别到章节，或第一个章节起始行 > 10，创建一个默认章节
    if (slices.isEmpty || (slices.isNotEmpty && slices.first.startLine > 10)) {
      slices.insert(
        0,
        _ChapterSlice(
          title: '开始',
          startLine: 0,
          endLine: slices.isNotEmpty ? slices.first.startLine - 1 : lines.length - 1,
        ),
      );
    }

    // 如果仍然没有章节，创建一个包含全部内容的章节
    if (slices.isEmpty) {
      slices.add(_ChapterSlice(
        title: title,
        startLine: 0,
        endLine: lines.length - 1,
      ));
    }

    // 转换为 Chapter 对象
    return slices.asMap().entries.map((MapEntry<int, _ChapterSlice> entry) {
      final int index = entry.key;
      final _ChapterSlice slice = entry.value;
      return Chapter(
        index: index,
        title: slice.title,
        startOffset: slice.startLine,
        endOffset: slice.endLine,
      );
    }).toList();
  }

  static Future<List<ChapterBlock>> _readChapterBlocksInIsolate({
    required String filePath,
    required Chapter chapter,
  }) async {
    final _DocxMetadata metadata = await _extractMetadata(filePath);
    final List<String> lines = metadata.fullText.split('\n');

    // 提取章节内容
    final int startLine = chapter.startOffset ?? 0;
    final int endLine = (chapter.endOffset ?? lines.length - 1).clamp(0, lines.length - 1);
    final String chapterText = lines
        .sublist(startLine, endLine + 1)
        .join('\n')
        .trim();

    if (chapterText.isEmpty) {
      return <ChapterBlock>[];
    }

    // 使用空行作为段落边界分段
    final List<ChapterBlock> blocks = <ChapterBlock>[];
    for (final String paragraph in chapterText.split(RegExp(r'\n\s*\n'))) {
      final String cleaned = TextCleaner.clean(paragraph).trim();
      if (cleaned.isEmpty) continue;
      final List<String> sentences = const SentenceSplitter(
        minLength: 20,
        softSplitLength: 80,
        maxLength: 105,
      ).split(cleaned);
      if (sentences.isEmpty) continue;
      blocks.add(ChapterBlock(sentences: sentences));
    }

    return blocks;
  }
}

/// 章节切片（内部使用）
class _ChapterSlice {
  _ChapterSlice({
    required this.title,
    required this.startLine,
    required this.endLine,
  });

  final String title;
  final int startLine;
  int endLine;
}
