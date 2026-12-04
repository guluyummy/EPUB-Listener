import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'text_processing.dart';

/// RTF 文档元数据
class _RtfMetadata {
  const _RtfMetadata({
    required this.title,
    required this.author,
    required this.fullText,
  });

  final String title;
  final String author;
  final String fullText;
}

/// Rich Text Format (RTF) 文档解析器。
///
/// 实现说明：
/// - 解析 RTF 控制字符和文本内容
/// - 提取元数据（标题、作者）
/// - 移除格式控制字符，保留纯文本
/// - 自动识别章节标题并分章
class RtfBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    debugPrint('[RTF] 开始解析: $filePath');
    final Book book = await Isolate.run(() => _parseInIsolate(filePath));
    debugPrint('[RTF] 解析完成: ${book.title}, 章节数=${book.chapters.length}');
    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[RTF] 读取章节: ${chapter.index} - ${chapter.title}');
    final List<ChapterBlock> blocks = await Isolate.run(
      () => _readChapterBlocksInIsolate(
        filePath: filePath,
        chapter: chapter,
      ),
    );
    debugPrint('[RTF] 章节读取完成: ${blocks.length} 块');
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
    final _RtfMetadata metadata = await _extractMetadata(filePath);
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

  /// 从 RTF 文件中提取元数据和文本内容
  static Future<_RtfMetadata> _extractMetadata(String filePath) async {
    final File file = File(filePath);
    final String rtfContent = await file.readAsString();

    String title = p.basenameWithoutExtension(filePath);
    String author = '未知作者';

    // 提取元数据
    // RTF 元数据格式: {\info{\title 标题}{\author 作者}}
    final RegExp titlePattern = RegExp(r'\\title\s+([^}]+)}');
    final RegExpMatch? titleMatch = titlePattern.firstMatch(rtfContent);
    if (titleMatch != null) {
      title = _cleanRtfText(titleMatch.group(1) ?? title);
    }

    final RegExp authorPattern = RegExp(r'\\author\s+([^}]+)}');
    final RegExpMatch? authorMatch = authorPattern.firstMatch(rtfContent);
    if (authorMatch != null) {
      author = _cleanRtfText(authorMatch.group(1) ?? author);
    }

    // 提取文本内容（移除 RTF 控制字符）
    String fullText = _extractPlainText(rtfContent);

    if (fullText.isEmpty) {
      throw Exception('RTF 文档为空或无法提取文本内容');
    }

    return _RtfMetadata(
      title: title,
      author: author,
      fullText: fullText,
    );
  }

  /// 从 RTF 内容中提取纯文本
  static String _extractPlainText(String rtfContent) {
    String text = rtfContent;

    // 1. 移除 RTF 头部
    text = text.replaceAll(RegExp(r'\\rtf\d+'), '');
    text = text.replaceAll(RegExp(r'\\ansi'), '');
    text = text.replaceAll(RegExp(r'\\deff\d+'), '');
    text = text.replaceAll(RegExp(r'\\deflang\d+'), '');

    // 2. 移除字体表 {\fonttbl...}
    text = text.replaceAll(RegExp(r'\{\\fonttbl[^}]*\}'), '');

    // 3. 移除颜色表 {\colortbl...}
    text = text.replaceAll(RegExp(r'\{\\colortbl[^}]*\}'), '');

    // 4. 移除样式表 {\stylesheet...}
    text = text.replaceAll(RegExp(r'\{\\stylesheet[^}]*\}'), '');

    // 5. 移除信息组 {\info...}
    text = text.replaceAll(RegExp(r'\{\\info[^}]*\}'), '');

    // 6. 移除文档格式控制字
    text = text.replaceAll(RegExp(r'\\viewkind\d+'), '');
    text = text.replaceAll(RegExp(r'\\uc\d+'), '');
    text = text.replaceAll(RegExp(r'\\pard'), '');
    text = text.replaceAll(RegExp(r'\\plain'), '');

    // 7. 移除字体控制字
    text = text.replaceAll(RegExp(r'\\f\d+'), '');
    text = text.replaceAll(RegExp(r'\\fs\d+'), '');
    text = text.replaceAll(RegExp(r'\\b\d*'), '');
    text = text.replaceAll(RegExp(r'\\i\d*'), '');
    text = text.replaceAll(RegExp(r'\\ul\d*'), '');
    text = text.replaceAll(RegExp(r'\\ulnone'), '');

    // 8. 移除颜色控制字
    text = text.replaceAll(RegExp(r'\\cf\d+'), '');
    text = text.replaceAll(RegExp(r'\\cb\d+'), '');

    // 9. 处理段落和换行
    text = text.replaceAll(RegExp(r'\\par\s*'), '\n');
    text = text.replaceAll(RegExp(r'\\line\s*'), '\n');

    // 10. 移除其他常见控制字
    text = text.replaceAll(RegExp(r'\\[a-z]+\d*\s*'), '');

    // 11. 移除大括号（保留内容）
    int braceDepth = 0;
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final String char = text[i];
      if (char == '{') {
        braceDepth++;
      } else if (char == '}') {
        braceDepth--;
      } else if (braceDepth == 0) {
        buffer.write(char);
      }
    }
    text = buffer.toString();

    // 12. 清理多余的空白
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    text = text.replaceAll(RegExp(r' {2,}'), ' ');
    text = text.trim();

    return text;
  }

  /// 清理 RTF 文本（移除控制字符）
  static String _cleanRtfText(String text) {
    return text
        .replaceAll(RegExp(r'\\[a-z]+\d*\s*'), '')
        .replaceAll(RegExp(r'[{}]'), '')
        .trim();
  }

  /// 将全文本切分成章节（使用智能章节识别）
  static List<Chapter> _splitIntoChapters({
    required String fullText,
    required String title,
  }) {
    final List<String> lines = fullText.split('\n');
    final List<_ChapterSlice> slices = <_ChapterSlice>[];

    // 章节标题正则（支持中英文）
    final RegExp chapterPattern = RegExp(
      r'^(?:'
      r'第[0-9一二三四五六七八九十百零〇]+[章节回卷部篇集]|'
      r'[0-9一二三四五六七八九十百零〇]+[\s、\.]*[章节回卷部篇集]|'
      r'Chapter\s+[0-9]+|'
      r'CHAPTER\s+[0-9]+|'
      r'[0-9]+[\s\.、]*.*'
      r')[：:\s]*.{0,30}',
      caseSensitive: false,
    );

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();
      if (line.isEmpty) continue;

      if (chapterPattern.hasMatch(line) && line.length < 50) {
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

    // 如果没有识别到章节，创建默认章节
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

    if (slices.isEmpty) {
      slices.add(_ChapterSlice(
        title: title,
        startLine: 0,
        endLine: lines.length - 1,
      ));
    }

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
    final _RtfMetadata metadata = await _extractMetadata(filePath);
    final List<String> lines = metadata.fullText.split('\n');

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
