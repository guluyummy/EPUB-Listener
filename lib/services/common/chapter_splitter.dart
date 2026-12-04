import '../../models/chapter_block.dart';
import '../text_processing.dart';

/// 章节切分工具类
///
/// 提供统一的章节识别和切分逻辑，消除各解析器中的重复代码。
class ChapterSplitter {
  /// 中文章节标题正则
  static final RegExp zhPattern = RegExp(
    r'^\s*第[零一二三四五六七八九十百千万两0-9]+[章节回卷集部篇](?:[：:\s　].*)?$',
  );

  /// 英文章节标题正则
  static final RegExp enPattern = RegExp(
    r'^\s*Chapter\s+\d+(?:[：:.\s].*)?$',
    caseSensitive: false,
  );

  /// 数字章节标题正则
  static final RegExp numPattern = RegExp(
    r'^\s*\d+(\.\d+)*[\s、．.][^\n]{1,50}$',
  );

  /// 默认章节块大小（字符数）
  static const int defaultChunkSize = 5000;

  /// 切分文本为章节
  ///
  /// 自动识别章节标题，如果找不到则按固定长度切分。
  ///
  /// 参数：
  /// - [text]: 要切分的完整文本
  /// - [fallbackChunkSize]: 无章节时按此大小切分（默认 5000 字符）
  ///
  /// 返回：章节切片列表
  static List<ChapterSlice> splitText(
    String text, {
    int fallbackChunkSize = defaultChunkSize,
  }) {
    if (text.trim().isEmpty) {
      return <ChapterSlice>[
        const ChapterSlice(title: '正文', startOffset: 0, endOffset: 0),
      ];
    }

    // 1. 尝试按章节标题切分
    final List<ChapterSlice> byPattern = _splitByPattern(text);
    if (byPattern.isNotEmpty) {
      return byPattern;
    }

    // 2. 降级到按固定长度切分
    return _splitByLength(text, chunkSize: fallbackChunkSize);
  }

  /// 按章节标题切分
  static List<ChapterSlice> _splitByPattern(String text) {
    final List<({String title, int offset})> headings =
        <({String title, int offset})>[];

    int offset = 0;
    final List<String> lines = text.split('\n');

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();

      if (line.isNotEmpty &&
          line.length <= 50 &&
          (zhPattern.hasMatch(line) ||
              enPattern.hasMatch(line) ||
              numPattern.hasMatch(line))) {
        headings.add((title: line, offset: offset));
      }

      offset += lines[i].length + (i < lines.length - 1 ? 1 : 0);
    }

    if (headings.isEmpty) {
      return <ChapterSlice>[];
    }

    // 生成章节切片
    final List<ChapterSlice> slices = <ChapterSlice>[];
    for (int i = 0; i < headings.length; i++) {
      final int start = headings[i].offset;
      final int end =
          i + 1 < headings.length ? headings[i + 1].offset : text.length;

      slices.add(
        ChapterSlice(
          title: headings[i].title,
          startOffset: start,
          endOffset: end,
        ),
      );
    }

    return slices;
  }

  /// 按固定长度切分
  static List<ChapterSlice> _splitByLength(
    String text, {
    required int chunkSize,
  }) {
    if (text.length <= chunkSize) {
      return <ChapterSlice>[
        ChapterSlice(title: '正文', startOffset: 0, endOffset: text.length),
      ];
    }

    final List<ChapterSlice> slices = <ChapterSlice>[];
    int start = 0;
    int part = 1;

    while (start < text.length) {
      int end = (start + chunkSize).clamp(0, text.length);

      // 尝试在换行处断开
      if (end < text.length) {
        final int nl = text.lastIndexOf('\n', end);
        if (nl > start + chunkSize ~/ 2) {
          end = nl + 1;
        }
      }

      slices.add(
        ChapterSlice(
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

  /// 将文本转换为段落块
  ///
  /// 按段落切分文本，每个段落内再按句子切分。
  ///
  /// 参数：
  /// - [text]: 要切分的文本
  /// - [sentenceSplitter]: 句子切分器（默认使用标准配置）
  ///
  /// 返回：段落块列表
  static List<ChapterBlock> textToBlocks(
    String text, {
    SentenceSplitter sentenceSplitter = const SentenceSplitter(
      minLength: 20,
      softSplitLength: 80,
      maxLength: 105,
    ),
  }) {
    final List<ChapterBlock> blocks = <ChapterBlock>[];

    for (final String paragraph in text.split(RegExp(r'\n\s*\n'))) {
      final String cleaned = TextCleaner.clean(paragraph).trim();
      if (cleaned.isEmpty) continue;

      final List<String> sentences = sentenceSplitter.split(cleaned);
      if (sentences.isEmpty) continue;

      blocks.add(ChapterBlock(sentences: sentences));
    }

    return blocks;
  }
}

/// 章节切片
///
/// 表示文本中的一个章节片段，包含标题和在原文中的起止位置。
class ChapterSlice {
  const ChapterSlice({
    required this.title,
    required this.startOffset,
    required this.endOffset,
  });

  /// 章节标题
  final String title;

  /// 起始位置（字符偏移）
  final int startOffset;

  /// 结束位置（字符偏移）
  final int endOffset;
}
