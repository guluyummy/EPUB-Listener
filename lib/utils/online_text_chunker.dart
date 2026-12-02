import '../models/chapter_block.dart';

/// 在线 LLM TTS 文本智能合并分段器。
///
/// 将零碎短句按自然段与标点边界合并为 150–250 字的连贯段落（硬上限 300 字），
/// 让大模型具备充足上下文，同时保持 UI 渲染块与朗读索引严格 1:1 对应。
class OnlineTextChunker {
  OnlineTextChunker._();

  static const int defaultMinChars = 150;
  static const int defaultTargetMaxChars = 250;
  static const int defaultHardMaxChars = 300;

  static final RegExp _splitPunctuation = RegExp(r'(?<=[。！？；.!?;，、,])\s*');

  /// 将章节块列表合并为适合在线 TTS 的段落块（每块 1 句，便于高亮 1:1 对应）。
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
    final List<String> pieces = text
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
