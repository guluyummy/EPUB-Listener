import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../exceptions/book_parser_exceptions.dart';
import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'common/chapter_splitter.dart';
import 'common/parse_result_cache.dart';

/// MOBI 文件元数据
class _MobiMetadata {
  const _MobiMetadata({
    required this.title,
    required this.author,
    required this.textRecords,
  });

  final String title;
  final String author;
  final List<Uint8List> textRecords;
}

/// MOBI/AZW 电子书解析器（基于 PDB 格式解析）。
///
/// 实现说明：
/// - MOBI 基于 PalmDB (PDB) 容器格式
/// - 支持 MOBI 和 AZW/AZW3 格式
/// - 提取纯文本内容并自动分章（类似 TXT 处理）
/// - 不支持复杂格式（图片、表格等），适合纯文本阅读
class MobiBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    try {
      // 检查缓存
      final Book? cachedBook =
          await ParseResultCache.instance.getBook<Book>(filePath);
      if (cachedBook != null) {
        debugPrint('[MOBI] 使用缓存结果: ${cachedBook.title}');
        return cachedBook;
      }

      debugPrint('[MOBI] 开始解析: $filePath');
      final FileStat sourceStat = await File(filePath).stat();
      final (Book book, String decoded) =
          await Isolate.run(() => _parseInIsolate(filePath));
      await ParseResultCache.instance
          .putFullText(filePath, decoded, sourceStat: sourceStat);
      debugPrint('[MOBI] 解析完成: ${book.title}, 章节数=${book.chapters.length}');

      // 缓存解析结果
      await ParseResultCache.instance.putBook(filePath, book);

      return book;
    } on FileSystemException catch (e) {
      throw BookParserException(
        userMessage: '无法访问文件',
        filePath: filePath,
        technicalDetail: e.message,
        originalException: e,
      );
    } on FormatException catch (e) {
      throw InvalidFormatException(
        filePath: filePath,
        message: '文件格式错误',
        expectedFormat: 'MOBI',
        technicalDetail: e.message,
        originalException: e,
      );
    } catch (e, stack) {
      debugPrint('[MOBI] 解析失败: $e\n$stack');
      throw BookParserException(
        userMessage: '解析失败',
        filePath: filePath,
        technicalDetail: e.toString(),
        suggestedAction: '请确认文件未损坏，或联系开发者',
      );
    }
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[MOBI] 读取章节: ${chapter.index} - ${chapter.title}');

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

    debugPrint('[MOBI] 章节 ${chapter.index} 排版块: ${blocks.length} 块');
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
      throw FileSystemException('MOBI 文件不存在', filePath);
    }

    final Uint8List bytes = await file.readAsBytes();
    final _MobiMetadata metadata = _parseMobi(bytes);

    // 合并所有文本记录
    final String fullText = _extractText(metadata.textRecords);

    // 自动分章（使用与 TXT 相同的策略）
    final List<_ChapterSlice> slices = _splitChapters(fullText);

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
        title: metadata.title.isNotEmpty
            ? metadata.title
            : p.basenameWithoutExtension(filePath),
        author: metadata.author,
        chapters: List<Chapter>.unmodifiable(chapters),
        importedAt: DateTime.now().millisecondsSinceEpoch,
      ),
      fullText
    );
  }

  static Future<String> _decodeFullText(String filePath) async {
    final Uint8List bytes = await File(filePath).readAsBytes();
    return _extractText(_parseMobi(bytes).textRecords);
  }

  /// 解析 MOBI 文件获取元数据和文本记录
  static _MobiMetadata _parseMobi(Uint8List bytes) {
    if (bytes.length < 78) {
      throw FormatException('文件太小，不是有效的 MOBI 文件');
    }

    final ByteData data = ByteData.sublistView(bytes);

    // 检查 PDB 文件头
    final String name = latin1.decode(bytes.sublist(0, 32)).trim();

    // 偏移 60: 记录数量
    final int numRecords = data.getUint16(76, Endian.big);

    if (numRecords == 0) {
      throw FormatException('MOBI 文件没有记录');
    }

    // 读取记录偏移表（从偏移 78 开始）
    final List<int> recordOffsets = <int>[];
    for (int i = 0; i < numRecords && 78 + i * 8 + 4 <= bytes.length; i++) {
      final int offset = data.getUint32(78 + i * 8, Endian.big);
      recordOffsets.add(offset);
    }

    if (recordOffsets.isEmpty) {
      throw FormatException('无法读取 MOBI 记录偏移');
    }

    // 读取 MOBI 头（通常在第一个记录）
    String title = name;
    String author = '';

    if (recordOffsets[0] + 16 <= bytes.length) {
      final int mobiHeaderOffset = recordOffsets[0] + 16;

      // 检查 MOBI 标识
      if (mobiHeaderOffset + 4 <= bytes.length) {
        final String mobiMagic = latin1.decode(
          bytes.sublist(mobiHeaderOffset, mobiHeaderOffset + 4),
        );

        if (mobiMagic == 'MOBI') {
          // 读取 MOBI 头中的元数据
          if (mobiHeaderOffset + 92 <= bytes.length) {
            final int fullNameOffset = data.getUint32(
              mobiHeaderOffset + 84,
              Endian.big,
            );
            final int fullNameLength = data.getUint32(
              mobiHeaderOffset + 88,
              Endian.big,
            );

            if (fullNameOffset > 0 &&
                fullNameLength > 0 &&
                fullNameOffset + fullNameLength <= bytes.length) {
              try {
                // 使用多编码尝试解码标题
                title = _tryDecode(
                  bytes.sublist(
                    fullNameOffset,
                    fullNameOffset + fullNameLength,
                  ),
                ).trim();
              } catch (_) {
                // 保持默认标题
              }
            }
          }
        }
      }
    }

    // 提取文本记录（通常从记录 1 开始）
    final List<Uint8List> textRecords = <Uint8List>[];
    for (int i = 1; i < numRecords && i < recordOffsets.length; i++) {
      final int start = recordOffsets[i];
      final int end =
          i + 1 < recordOffsets.length ? recordOffsets[i + 1] : bytes.length;

      if (start < end && end <= bytes.length) {
        textRecords.add(bytes.sublist(start, end));
      }
    }

    return _MobiMetadata(
      title: title,
      author: author,
      textRecords: textRecords,
    );
  }

  /// 从文本记录中提取纯文本
  static String _extractText(List<Uint8List> records) {
    final StringBuffer buffer = StringBuffer();

    for (final Uint8List record in records) {
      try {
        // 尝试多种编码解码
        String text = _tryDecode(record);

        // 移除 HTML 标签（MOBI 可能包含简单的 HTML）
        text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');

        // 规范化空白字符
        text = text
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n')
            .replaceAll(RegExp(r'[ \t]+'), ' ');

        buffer.write(text);
      } catch (_) {
        // 跳过无法解码的记录
        continue;
      }
    }

    return buffer.toString();
  }

  /// 尝试多种编码解码
  static String _tryDecode(Uint8List bytes) {
    // 1. 尝试 UTF-8
    try {
      final String text = utf8.decode(bytes, allowMalformed: false);
      // 检查是否有乱码字符
      if (!text.contains('�')) {
        return text;
      }
    } catch (_) {}

    // 2. 尝试 Latin1（许多英文 MOBI 使用此编码）
    try {
      return latin1.decode(bytes);
    } catch (_) {}

    // 3. fallback 到 UTF-8 允许错误
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// 自动分章（使用公共的 ChapterSplitter 工具）
  static List<_ChapterSlice> _splitChapters(String text) {
    if (text.trim().isEmpty) {
      return <_ChapterSlice>[
        const _ChapterSlice(title: '正文', startOffset: 0, endOffset: 0),
      ];
    }

    // 使用公共工具类进行章节切分
    final List<ChapterSlice> slices = ChapterSplitter.splitText(
      text,
      fallbackChunkSize: 5000,
    );

    // 转换为内部类型
    return slices
        .map(
          (ChapterSlice slice) => _ChapterSlice(
            title: slice.title,
            startOffset: slice.startOffset,
            endOffset: slice.endOffset,
          ),
        )
        .toList();
  }
}

class _ChapterSlice {
  const _ChapterSlice({
    required this.title,
    required this.startOffset,
    required this.endOffset,
  });

  final String title;
  final int startOffset;
  final int endOffset;
}
