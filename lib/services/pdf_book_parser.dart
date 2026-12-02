import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_text/pdf_text.dart';

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'text_processing.dart';

/// PDF 章节切片结果
class _PdfChapterSlice {
  const _PdfChapterSlice({
    required this.title,
    required this.startOffset,
    required this.endOffset,
  });

  final String title;
  final int startOffset;
  final int endOffset;
}

/// PDF 文档解析器（提取纯文本并自动分章）。
///
/// 实现说明：
/// - 使用 pdf_text 包提取 PDF 文本内容
/// - 自动识别章节标题（类似 TXT/MOBI 处理）
/// - 不保留格式、图片等复杂元素
/// - 适合纯文本阅读场景
class PdfBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    debugPrint('[PDF] 开始解析: $filePath');
    final Book book = await Isolate.run(() => _parseInIsolate(filePath));
    debugPrint('[PDF] 解析完成: ${book.title}, 章节数=${book.chapters.length}');
    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[PDF] 读取章节: ${chapter.index} - ${chapter.title}');
    final List<ChapterBlock> blocks = await Isolate.run(
      () => _readChapterBlocksInIsolate(
        filePath: filePath,
        startOffset: chapter.startOffset,
        endOffset: chapter.endOffset,
      ),
    );
    debugPrint('[PDF] 章节 ${chapter.index} 排版块: ${blocks.length} 块');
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
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('PDF 文件不存在', filePath);
    }

    // 提取 PDF 文本
    final PDFDoc doc = await PDFDoc.fromFile(file);
    final String fullText = await doc.text;

    if (fullText.trim().isEmpty) {
      throw FormatException('PDF 文件不包含可提取的文本（可能是扫描版或图片PDF）');
    }

    // 自动分章
    final List<_PdfChapterSlice> slices = _splitChapters(fullText);

    final List<Chapter> chapters = List<Chapter>.generate(
      slices.length,
      (int i) => Chapter(
        index: i,
        title: slices[i].title,
        startOffset: slices[i].startOffset,
        endOffset: slices[i].endOffset,
      ),
      growable: false,
    );

    return Book(
      id: Book.idFromPath(filePath),
      filePath: filePath,
      title: p.basenameWithoutExtension(filePath),
      author: '',
      chapters: List<Chapter>.unmodifiable(chapters),
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static Future<List<ChapterBlock>> _readChapterBlocksInIsolate({
    required String filePath,
    required int? startOffset,
    required int? endOffset,
  }) async {
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('PDF 文件不存在', filePath);
    }

    final PDFDoc doc = await PDFDoc.fromFile(file);
    final String fullText = await doc.text;

    final int start = (startOffset ?? 0).clamp(0, fullText.length);
    final int end = (endOffset ?? fullText.length).clamp(start, fullText.length);
    final String section = fullText.substring(start, end);

    // 按段落切分
    final List<ChapterBlock> blocks = <ChapterBlock>[];
    for (final String paragraph in section.split(RegExp(r'\n\s*\n'))) {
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

  /// 自动分章（识别常见章节标题模式）
  static List<_PdfChapterSlice> _splitChapters(String text) {
    if (text.trim().isEmpty) {
      return <_PdfChapterSlice>[
        const _PdfChapterSlice(title: '正文', startOffset: 0, endOffset: 0),
      ];
    }

    final RegExp zhPattern = RegExp(
      r'^\s*第[零一二三四五六七八九十百千万两0-9]+[章节回卷集部篇](?:[：:\s　].*)?$',
    );
    final RegExp enPattern = RegExp(
      r'^\s*Chapter\s+\d+(?:[：:.\s].*)?$',
      caseSensitive: false,
    );
    final RegExp sectionPattern = RegExp(
      r'^\s*\d+(\.\d+)*\s+[^\n]{1,50}$',
    );

    final List<({String title, int offset})> headings =
        <({String title, int offset})>[];

    int offset = 0;
    final List<String> lines = text.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();
      if (line.isNotEmpty &&
          line.length <= 60 &&
          (zhPattern.hasMatch(line) ||
              enPattern.hasMatch(line) ||
              sectionPattern.hasMatch(line))) {
        headings.add((title: line, offset: offset));
      }
      offset += lines[i].length + (i < lines.length - 1 ? 1 : 0);
    }

    // 如果找到章节标题
    if (headings.isNotEmpty) {
      final List<_PdfChapterSlice> slices = <_PdfChapterSlice>[];
      for (int i = 0; i < headings.length; i++) {
        final int start = headings[i].offset;
        final int end = i + 1 < headings.length
            ? headings[i + 1].offset
            : text.length;
        slices.add(
          _PdfChapterSlice(
            title: headings[i].title,
            startOffset: start,
            endOffset: end,
          ),
        );
      }
      return slices;
    }

    // 没有找到章节，按固定长度切分
    const int chunkSize = 5000;
    if (text.length <= chunkSize) {
      return <_PdfChapterSlice>[
        _PdfChapterSlice(title: '正文', startOffset: 0, endOffset: text.length),
      ];
    }

    final List<_PdfChapterSlice> slices = <_PdfChapterSlice>[];
    int start = 0;
    int part = 1;
    while (start < text.length) {
      int end = (start + chunkSize).clamp(0, text.length);
      if (end < text.length) {
        final int nl = text.lastIndexOf('\n', end);
        if (nl > start + chunkSize ~/ 2) {
          end = nl + 1;
        }
      }
      slices.add(
        _PdfChapterSlice(
          title: '第 $part 部分',
          startOffset: start,
          endOffset: end,
        ),
      );
      start = end;
      part++;
    }
    return slices;
  }
}
