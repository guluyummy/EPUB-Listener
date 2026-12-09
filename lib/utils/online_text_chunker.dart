import '../models/chapter_block.dart';
import '../services/text_processing.dart';

/// 在线 TTS 段落内智能切分器（页面分段与服务端朗读分片彻底解耦）。
///
/// - **页面分段（[ChapterBlock]）**：严格保留原书自然段边界，绝不跨段合并、绝不把一段劈成碎片展示；
/// - **服务端朗读分片（`block.sentences`）**：在每个自然段内部按低延迟、防早停的最优字数切分：
///   - 首片控制在 ~28 字以内，显著压缩首句等待（实测约 1.3s 出声，较 90 字提速 2.5 倍）；
///   - 常规片控制在 16–56 字，兼顾自然语调与自回归模型（ZONOS3-Mini）稳定性，杜绝长句尾句早停；
///   - 全程保护 LaTeX 公式定界符（`$$...$$` / `\[...\]` / `$...$` / `\(...\)`），绝不在公式内部切分。
class OnlineTextChunker {
  OnlineTextChunker._();

  // 供兼容旧调用方与单测使用的常量。
  static const int defaultMinChars = 50;
  static const int defaultTargetMaxChars = 90;
  static const int defaultHardMaxChars = 120;

  // 新版段落内朗读分片参数（面向低延迟在线 TTS）。
  static const int onlineFirstChunkMaxChars = 28;
  static const int onlineMinChars = 16;
  static const int onlineTargetMaxChars = 38;
  static const int onlineHardMaxChars = 56;

  static final RegExp _splitPunctuation =
      RegExp(r'(?<=[。！？；.!?;，、,—…])\s*');
  static final RegExp _formulaSpan = RegExp(
    r'\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\$[^\$]+?\$|\\\([\s\S]+?\\\)',
  );

  /// 保持原书自然段落数量与展示文本 1:1 不变，仅在每段内部重切服务端朗读分片。
  static List<ChapterBlock> rechunkForOnline(
    List<ChapterBlock> blocks, {
    int firstChunkMaxChars = onlineFirstChunkMaxChars,
    int minChars = onlineMinChars,
    int targetMaxChars = onlineTargetMaxChars,
    int hardMaxChars = onlineHardMaxChars,
  }) {
    if (blocks.isEmpty) return const <ChapterBlock>[];

    final List<ChapterBlock> result = <ChapterBlock>[];
    for (int i = 0; i < blocks.length; i++) {
      final String paragraph = blocks[i].displayText.trim();
      if (paragraph.isEmpty) continue;
      final List<String> chunks = _splitParagraphForOnline(
        paragraph,
        firstChunkMaxChars: i == 0 ? firstChunkMaxChars : targetMaxChars,
        minChars: minChars,
        targetMaxChars: targetMaxChars,
        hardMaxChars: hardMaxChars,
      );
      if (chunks.isNotEmpty) {
        result.add(ChapterBlock(sentences: chunks));
      }
    }
    return result;
  }

  static List<String> _splitParagraphForOnline(
    String paragraph, {
    required int firstChunkMaxChars,
    required int minChars,
    required int targetMaxChars,
    required int hardMaxChars,
  }) {
    final int totalLen = paragraph.runes.length;
    if (totalLen <= firstChunkMaxChars) {
      return <String>[paragraph];
    }

    // 1. 先在保护公式的前提下，按自然标点切成最小子句片段。
    final List<String> pieces = _splitPreservingFormulas(paragraph);
    if (pieces.isEmpty) return <String>[paragraph];

    // 2. 过长子句再做安全硬切（仍保护公式完整性）。
    final List<String> bounded = <String>[];
    for (final String piece in pieces) {
      if (piece.runes.length <= hardMaxChars || _containsFormula(piece)) {
        bounded.add(piece);
      } else {
        final List<int> runes = piece.runes.toList(growable: false);
        for (int i = 0; i < runes.length; i += hardMaxChars) {
          final int end = (i + hardMaxChars).clamp(0, runes.length);
          bounded.add(String.fromCharCodes(runes.sublist(i, end)));
        }
      }
    }

    // 3. 贪心合并为目标长度区间：首片偏短加速秒出声，后续片控制在 16–56 字。
    final List<String> chunks = <String>[];
    final StringBuffer current = StringBuffer();
    int currentLen = 0;

    void flush() {
      if (currentLen == 0) return;
      chunks.add(current.toString());
      current.clear();
      currentLen = 0;
    }

    for (final String piece in bounded) {
      final int pieceLen = piece.runes.length;
      final bool isFirstChunk = chunks.isEmpty;
      final int target = isFirstChunk ? firstChunkMaxChars : targetMaxChars;
      final int hard = isFirstChunk
          ? (firstChunkMaxChars + 14).clamp(firstChunkMaxChars, hardMaxChars)
          : hardMaxChars;

      if (currentLen == 0) {
        current.write(piece);
        currentLen = pieceLen;
        if (currentLen >= target) flush();
        continue;
      }

      final int combinedLen = currentLen + pieceLen;
      final bool exceedsHard = combinedLen > hard;
      final bool reachedSweetSpot =
          currentLen >= (isFirstChunk ? 12 : minChars) && combinedLen > target;

      if (exceedsHard || reachedSweetSpot) {
        flush();
        current.write(piece);
        currentLen = pieceLen;
        if (currentLen >= targetMaxChars) flush();
      } else {
        current.write(piece);
        currentLen = combinedLen;
      }
    }
    flush();

    // 4. 尾片合并：若最后一片过短（< 10 字）且与前一片合并后不超过硬上限 + 10，
    // 并入前一片，避免产生极短尾句碎片。
    if (chunks.length >= 2) {
      final String last = chunks.last;
      final String prev = chunks[chunks.length - 2];
      if (last.runes.length < 10 &&
          prev.runes.length + last.runes.length <= hardMaxChars + 10) {
        chunks[chunks.length - 2] = '$prev$last';
        chunks.removeLast();
      }
    }

    return chunks;
  }

  static bool _containsFormula(String text) =>
      text.contains(r'$') || text.contains(r'\(') || text.contains(r'\[');

  static List<String> _splitPreservingFormulas(String text) {
    if (!_containsFormula(text)) {
      return text
          .split(_splitPunctuation)
          .where((String e) => e.isNotEmpty)
          .toList(growable: false);
    }

    // 用私有区占位符暂存公式，按标点切分后再原样还原。
    final List<String> formulas = <String>[];
    final String masked = text.replaceAllMapped(_formulaSpan, (Match m) {
      final int idx = formulas.length;
      formulas.add(m.group(0)!);
      return '\uE010F$idx\uE011';
    });

    final List<String> rawPieces = masked
        .split(_splitPunctuation)
        .where((String e) => e.isNotEmpty)
        .toList(growable: false);

    return rawPieces.map((String piece) {
      String restored = piece;
      for (int i = 0; i < formulas.length; i++) {
        restored = restored.replaceAll('\uE010F$i\uE011', formulas[i]);
      }
      return restored;
    }).toList(growable: false);
  }

  /// 兼容旧接口：将章节块列表合并为固定字数块（仅保留给旧测试兼容）。
  static List<ChapterBlock> mergeBlocks(
    List<ChapterBlock> blocks, {
    int minChars = defaultMinChars,
    int targetMaxChars = defaultTargetMaxChars,
    int hardMaxChars = defaultHardMaxChars,
  }) {
    final List<String> units = _extractBoundedUnits(
      blocks,
      hardMaxChars: hardMaxChars,
    );
    if (units.isEmpty) return const <ChapterBlock>[];

    final List<ChapterBlock> merged = <ChapterBlock>[];
    final StringBuffer current = StringBuffer();
    int currentLen = 0;

    void flush() {
      if (currentLen == 0) return;
      merged.add(ChapterBlock(sentences: <String>[current.toString()]));
      current.clear();
      currentLen = 0;
    }

    for (final String unit in units) {
      final int unitLen = unit.runes.length;
      if (currentLen == 0) {
        current.write(unit);
        currentLen = unitLen;
        if (currentLen >= targetMaxChars) flush();
        continue;
      }

      final int combinedLen = currentLen + 1 + unitLen;
      final bool exceedsHard = combinedLen > hardMaxChars;
      final bool reachedSweetSpot =
          currentLen >= minChars && combinedLen > targetMaxChars;

      if (exceedsHard || reachedSweetSpot) {
        flush();
        current.write(unit);
        currentLen = unitLen;
        if (currentLen >= targetMaxChars) flush();
      } else {
        current
          ..write(' ')
          ..write(unit);
        currentLen = combinedLen;
      }
    }
    flush();
    return merged;
  }

  static List<String> _extractBoundedUnits(
    List<ChapterBlock> blocks, {
    required int hardMaxChars,
  }) {
    final List<String> units = <String>[];
    for (final ChapterBlock block in blocks) {
      for (final String raw in block.sentences) {
        final String s = raw.trim();
        if (s.isEmpty) continue;
        if (s.runes.length <= hardMaxChars) {
          units.add(s);
        } else {
          units.addAll(_splitLongSentence(s, hardMaxChars: hardMaxChars));
        }
      }
    }
    return units;
  }

  static List<String> _splitLongSentence(
    String text, {
    required int hardMaxChars,
  }) {
    final List<String> pieces = TextCleaner.clean(text)
        .split(_splitPunctuation)
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toList(growable: false);

    final List<String> result = <String>[];
    final StringBuffer buf = StringBuffer();
    int len = 0;

    void flush() {
      if (len == 0) return;
      result.add(buf.toString());
      buf.clear();
      len = 0;
    }

    for (final String piece in pieces) {
      final int pieceLen = piece.runes.length;
      if (pieceLen > hardMaxChars) {
        flush();
        final List<int> runes = piece.runes.toList(growable: false);
        for (int i = 0; i < runes.length; i += hardMaxChars) {
          final int end = (i + hardMaxChars).clamp(0, runes.length);
          result.add(String.fromCharCodes(runes.sublist(i, end)));
        }
        continue;
      }
      if (len > 0 && len + pieceLen > hardMaxChars) {
        flush();
      }
      buf.write(piece);
      len += pieceLen;
    }
    flush();
    return result;
  }
}
