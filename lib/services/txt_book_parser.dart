import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:charset/charset.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import '../utils/text_util.dart';
import 'book_parser.dart';
import 'common/chapter_splitter.dart';
import 'common/parse_result_cache.dart';

/// TXT 章节切片结果（含标题与在规范化文本中的字符偏移范围）。
class TxtChapterSlice {
  const TxtChapterSlice({
    required this.title,
    required this.startOffset,
    required this.endOffset,
  });

  final String title;
  final int startOffset;
  final int endOffset;
}

/// TXT 字节流编码检测与解码器（UTF-8 / UTF-16 / GBK 回退）。
class TxtDecoder {
  TxtDecoder._();

  /// 自动识别 BOM 或字节编码并解码为统一 `\n` 换行的文本。
  static String decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return '';

    String text;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      text = utf8.decode(bytes.sublist(3), allowMalformed: true);
    } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      text = utf16.decode(bytes.sublist(2));
    } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      text = utf16.decode(bytes.sublist(2));
    } else {
      try {
        text = utf8.decode(bytes, allowMalformed: false);
      } on FormatException {
        text = const GbkCodec(allowMalformed: true).decode(bytes);
      }
    }

    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
}

/// TXT 自动分章器：优先正则匹配中英文章节标题，无标题时按固定字数切分兜底。
class TxtChapterSplitter {
  TxtChapterSplitter._();

  static const int defaultFallbackChunkSize = 5000;
  static const int _maxTitleLength = 50;

  static final RegExp _zhChapterPattern = RegExp(
    r'^\s*第[零一二三四五六七八九十百千万两0-9]+[章节回卷集部篇](?:[：:\s\u3000].*)?$',
  );
  static final RegExp _enChapterPattern = RegExp(
    r'^\s*Chapter\s+\d+(?:[：:.\s].*)?$',
    caseSensitive: false,
  );
  static final RegExp _specialSectionPattern = RegExp(
    r'^\s*(?:序章|楔子|前言|引子|尾声|终章|番外(?:\s*[一二三四五六七八九十0-9]*)?)(?:[：:\s\u3000].*)?$',
  );

  /// 判断单行是否为章节标题。
  static bool isChapterHeading(String line) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.length > _maxTitleLength) return false;
    return _zhChapterPattern.hasMatch(trimmed) ||
        _enChapterPattern.hasMatch(trimmed) ||
        _specialSectionPattern.hasMatch(trimmed);
  }

  /// 对已规范化换行的 TXT 全文进行分章。
  static List<TxtChapterSlice> splitChapters(
    String text, {
    int fallbackChunkSize = defaultFallbackChunkSize,
  }) {
    if (text.trim().isEmpty) return const <TxtChapterSlice>[];

    final List<({String title, int offset})> headings =
        <({String title, int offset})>[];

    int offset = 0;
    final List<String> lines = text.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      if (isChapterHeading(line)) {
        headings.add((title: line.trim(), offset: offset));
      }
      offset += line.length + (i < lines.length - 1 ? 1 : 0);
    }

    if (headings.isNotEmpty) {
      final List<TxtChapterSlice> slices = <TxtChapterSlice>[];
      // 第一章标题前若有有效前言，保留为「序」。
      if (headings.first.offset > 0) {
        final String preface = text.substring(0, headings.first.offset);
        if (TextUtil.hasReadableContent(preface)) {
          slices.add(
            TxtChapterSlice(
              title: '序',
              startOffset: 0,
              endOffset: headings.first.offset,
            ),
          );
        }
      }

      for (int i = 0; i < headings.length; i++) {
        final int start = headings[i].offset;
        final int end =
            i + 1 < headings.length ? headings[i + 1].offset : text.length;
        slices.add(
          TxtChapterSlice(
            title: headings[i].title,
            startOffset: start,
            endOffset: end,
          ),
        );
      }
      return slices;
    }

    return _splitByChunkSize(text, fallbackChunkSize);
  }

  static List<TxtChapterSlice> _splitByChunkSize(String text, int chunkSize) {
    if (text.length <= chunkSize) {
      return <TxtChapterSlice>[
        TxtChapterSlice(title: '第 1 章', startOffset: 0, endOffset: text.length),
      ];
    }

    final List<TxtChapterSlice> slices = <TxtChapterSlice>[];
    int start = 0;
    int part = 1;
    while (start < text.length) {
      int end = (start + chunkSize).clamp(0, text.length);
      if (end < text.length) {
        // 尽量在换行符处切分，避免切断段落与句子。
        final int nl = text.lastIndexOf('\n', end);
        if (nl > start + (chunkSize ~/ 2)) {
          end = nl + 1;
        }
      }
      slices.add(
        TxtChapterSlice(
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

/// TXT 电子书解析器（后台 Isolate 执行解码与分章）。
class TxtBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    // 检查缓存
    final Book? cachedBook =
        await ParseResultCache.instance.getBook<Book>(filePath);
    if (cachedBook != null) {
      debugPrint('[TXT] 使用缓存结果: ${cachedBook.title}');
      return cachedBook;
    }

    debugPrint('[TXT] 开始解析: $filePath');
    final FileStat sourceStat = await File(filePath).stat();
    final (Book book, String decoded) =
        await Isolate.run(() => _parseInIsolate(filePath));
    await ParseResultCache.instance
        .putFullText(filePath, decoded, sourceStat: sourceStat);
    debugPrint('[TXT] 解析完成: ${book.title}, 章节数=${book.chapters.length}');

    // 缓存解析结果
    await ParseResultCache.instance.putBook(filePath, book);

    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[TXT] 读取章节: ${chapter.index} - ${chapter.title}');

    final ParseResultCache cache = ParseResultCache.instance;
    final String? cached = await cache.getFullText(filePath);
    final String text;
    if (cached != null) {
      text = cached;
    } else {
      final FileStat sourceStat = await File(filePath).stat();
      text = await Isolate.run(() => _decodeFullText(filePath));
      await cache.putFullText(filePath, text, sourceStat: sourceStat);
    }
    final int start = (chapter.startOffset ?? 0).clamp(0, text.length);
    final int end =
        (chapter.endOffset ?? text.length).clamp(start, text.length);
    final String section = text.substring(start, end);
    final List<ChapterBlock> blocks = await Isolate.run(
      () => ChapterSplitter.textToBlocks(section),
    );

    debugPrint('[TXT] 章节 ${chapter.index} 排版块: ${blocks.length} 块');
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

  static Future<(Book, String)> _parseInIsolate(String filePath) async {
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('TXT 文件不存在', filePath);
    }
    final Uint8List bytes = await file.readAsBytes();
    final String text = TxtDecoder.decodeBytes(bytes);
    final List<TxtChapterSlice> slices = TxtChapterSplitter.splitChapters(text);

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

    return (
      Book(
        id: Book.idFromPath(filePath),
        filePath: filePath,
        title: p.basenameWithoutExtension(filePath),
        author: '',
        chapters: List<Chapter>.unmodifiable(chapters),
        importedAt: DateTime.now().millisecondsSinceEpoch,
      ),
      text
    );
  }

  static Future<String> _decodeFullText(String filePath) async {
    return TxtDecoder.decodeBytes(await File(filePath).readAsBytes());
  }
}
