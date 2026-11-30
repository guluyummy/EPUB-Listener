/// 滑动窗口边界计算工具（纯函数，便于单测）。
class WindowUtil {
  WindowUtil._();

  /// 预合成窗口：播放 N 时返回 N+1 ~ N+prefetchWindow。
  static List<int> prefetchIndexes({
    required int currentIndex,
    required int total,
    required int prefetchWindow,
  }) {
    final List<int> result = <int>[];
    for (int offset = 1; offset <= prefetchWindow; offset++) {
      final int index = currentIndex + offset;
      if (index >= total) break;
      result.add(index);
    }
    return List<int>.unmodifiable(result);
  }

  /// 安全的清理起点：只删 [index-2] 及更早，保留 N-1 供「上一句」回切。
  ///
  /// 例如 currentIndex=5 → 返回 4（删除 index<4 的，即 0~3；保留 4、5）。
  static int cleanupBeforeIndex(int currentIndex) {
    if (currentIndex < 2) return 0;
    return currentIndex - 1;
  }

  /// 判断给定句索引是否应被清理。
  static bool shouldCleanup({
    required int sentenceIndex,
    required int currentIndex,
  }) {
    return sentenceIndex < cleanupBeforeIndex(currentIndex);
  }

  /// 是否需要从内存索引中淘汰某个缓存 key（格式为 `'章_句'`）。
  ///
  /// 必须同时比较章节号与句号：只看句号会把其它章节的条目误判为残留，
  /// 导致跨章阅读时路径索引无界增长。
  static bool shouldPruneKey(
    String key, {
    required int chapterIndex,
    required int keepFromSentence,
  }) {
    final List<String> parts = key.split('_');
    if (parts.length < 2) return true;
    final int? chapter = int.tryParse(parts[parts.length - 2]);
    final int? sentence = int.tryParse(parts[parts.length - 1]);
    if (chapter == null || sentence == null) return true;
    if (chapter < chapterIndex) return true;
    return chapter == chapterIndex && sentence < keepFromSentence;
  }

  /// 超出上限时需要淘汰的条目数。
  static int overflowCount({required int length, required int maxEntries}) {
    final int overflow = length - maxEntries;
    return overflow > 0 ? overflow : 0;
  }
}
