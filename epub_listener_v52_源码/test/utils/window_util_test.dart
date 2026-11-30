import 'package:epub_listener/utils/window_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WindowUtil 预合成窗口', () {
    test('播放第 5 句时预合成 6/7/8', () {
      final List<int> targets = WindowUtil.prefetchIndexes(
        currentIndex: 5,
        total: 20,
        prefetchWindow: 3,
      );
      expect(targets, <int>[6, 7, 8]);
    });

    test('接近结尾时不越界', () {
      final List<int> targets = WindowUtil.prefetchIndexes(
        currentIndex: 18,
        total: 20,
        prefetchWindow: 3,
      );
      expect(targets, <int>[19]);
    });

    test('已经是最后一句时返回空', () {
      final List<int> targets = WindowUtil.prefetchIndexes(
        currentIndex: 19,
        total: 20,
        prefetchWindow: 3,
      );
      expect(targets, isEmpty);
    });
  });

  group('WindowUtil 安全清理（保留 N-1）', () {
    test('播放第 5 句时清理起点为 4（保留 4 和 5）', () {
      expect(WindowUtil.cleanupBeforeIndex(5), 4);
      expect(WindowUtil.shouldCleanup(sentenceIndex: 3, currentIndex: 5), true);
      expect(
          WindowUtil.shouldCleanup(sentenceIndex: 4, currentIndex: 5), false);
      expect(
          WindowUtil.shouldCleanup(sentenceIndex: 5, currentIndex: 5), false);
    });

    test('开头的句子不清理任何文件', () {
      expect(WindowUtil.cleanupBeforeIndex(0), 0);
      expect(WindowUtil.cleanupBeforeIndex(1), 0);
      expect(
          WindowUtil.shouldCleanup(sentenceIndex: 0, currentIndex: 1), false);
    });

    test('切回上一句时 N-1 的文件被保留', () {
      // 播放到第 6 句后，第 5 句（上一句）的文件仍在
      expect(
        WindowUtil.shouldCleanup(sentenceIndex: 5, currentIndex: 6),
        false,
        reason: 'N-1 必须保留，供「上一句」回切',
      );
    });
  });

  group('WindowUtil 内存索引淘汰（防跨章无界增长）', () {
    test('同章旧句子需要淘汰，N-1 保留', () {
      expect(
        WindowUtil.shouldPruneKey(
          '3_2',
          chapterIndex: 3,
          keepFromSentence: 4,
        ),
        true,
      );
      expect(
        WindowUtil.shouldPruneKey(
          '3_4',
          chapterIndex: 3,
          keepFromSentence: 4,
        ),
        false,
        reason: 'N-1（此处 index=4）必须保留',
      );
    });

    test('其它章节的条目一律淘汰（旧实现只看句号会残留）', () {
      expect(
        WindowUtil.shouldPruneKey(
          '1_99',
          chapterIndex: 5,
          keepFromSentence: 2,
        ),
        true,
        reason: '章号更小的条目即使句号很大也必须淘汰',
      );
      expect(
        WindowUtil.shouldPruneKey(
          '7_0',
          chapterIndex: 5,
          keepFromSentence: 2,
        ),
        false,
        reason: '更大章节的条目不在本次清理范围',
      );
    });

    test('非法 key 直接淘汰，避免脏数据常驻', () {
      expect(
        WindowUtil.shouldPruneKey('bad', chapterIndex: 0, keepFromSentence: 0),
        true,
      );
      expect(
        WindowUtil.shouldPruneKey('x_y', chapterIndex: 0, keepFromSentence: 0),
        true,
      );
    });

    test('超出上限时才返回淘汰数量', () {
      expect(WindowUtil.overflowCount(length: 10, maxEntries: 48), 0);
      expect(WindowUtil.overflowCount(length: 48, maxEntries: 48), 0);
      expect(WindowUtil.overflowCount(length: 51, maxEntries: 48), 3);
    });
  });
}
