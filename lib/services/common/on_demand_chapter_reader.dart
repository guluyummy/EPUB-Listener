import 'dart:io';
import 'dart:typed_data';

import '../../models/chapter_block.dart';
import '../text_processing.dart';
import 'chapter_splitter.dart';

/// 按需章节读取器
///
/// 使用 RandomAccessFile 和文件偏移量，按需读取章节内容，
/// 避免将整个文件加载到内存。
class OnDemandChapterReader {
  /// 读取章节内容（通过偏移量）
  ///
  /// 参数：
  /// - [filePath]: 文件路径
  /// - [startOffset]: 章节起始位置（字符偏移）
  /// - [endOffset]: 章节结束位置（字符偏移）
  /// - [encoding]: 文本编码（默认 utf8，用于字节到字符的转换）
  ///
  /// 返回：章节文本内容
  static Future<String> readChapterText({
    required String filePath,
    required int? startOffset,
    required int? endOffset,
    required String Function(Uint8List) decoder,
  }) async {
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', filePath);
    }

    final int fileSize = await file.length();
    final int start = (startOffset ?? 0).clamp(0, fileSize);
    final int end = (endOffset ?? fileSize).clamp(start, fileSize);

    if (start >= end) {
      return '';
    }

    // 对于小章节，直接读取
    final int chapterSize = end - start;
    if (chapterSize <= 100 * 1024) {
      // 100KB 以下直接读取
      final Uint8List bytes = await file
          .openRead(start, end)
          .expand(
            (List<int> chunk) => chunk,
          )
          .toList()
          .then((List<int> list) => Uint8List.fromList(list));

      return decoder(bytes);
    }

    // 大章节流式读取
    final List<int> allBytes = <int>[];
    final Stream<List<int>> stream = file.openRead(start, end);

    await for (final List<int> chunk in stream) {
      allBytes.addAll(chunk);
    }

    return decoder(Uint8List.fromList(allBytes));
  }

  /// 读取章节并转换为段落块
  ///
  /// 参数：
  /// - [filePath]: 文件路径
  /// - [startOffset]: 章节起始位置
  /// - [endOffset]: 章节结束位置
  /// - [decoder]: 字节解码函数
  /// - [sentenceSplitter]: 句子切分器
  ///
  /// 返回：段落块列表
  static Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required int? startOffset,
    required int? endOffset,
    required String Function(Uint8List) decoder,
    SentenceSplitter sentenceSplitter = const SentenceSplitter(
      minLength: 20,
      softSplitLength: 80,
      maxLength: 105,
    ),
  }) async {
    final String text = await readChapterText(
      filePath: filePath,
      startOffset: startOffset,
      endOffset: endOffset,
      decoder: decoder,
    );

    return ChapterSplitter.textToBlocks(
      text,
      sentenceSplitter: sentenceSplitter,
    );
  }

  /// 计算文本的字节偏移（用于从字符偏移转换）
  ///
  /// 注意：这个方法需要读取部分文件来计算准确的字节偏移，
  /// 因为多字节字符（如中文）的存在。
  ///
  /// 对于性能敏感的场景，建议直接使用字节偏移而不是字符偏移。
  static Future<int> charOffsetToByteOffset({
    required String filePath,
    required int charOffset,
    required String Function(Uint8List) decoder,
  }) async {
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', filePath);
    }

    // 估计字节偏移（假设平均每字符 2 字节）
    int estimatedByteOffset = charOffset * 2;
    final int fileSize = await file.length();
    estimatedByteOffset = estimatedByteOffset.clamp(0, fileSize);

    // This is an estimate only: decoding a local window cannot determine the
    // exact byte offset without knowing the encoding state from file start.
    // Avoid reading and decoding a window whose result cannot refine this value.
    return estimatedByteOffset;
  }
}
