import 'package:flutter/foundation.dart';

import 'tts_isolate_service.dart';

/// 整章后台空闲预缓存的进度状态。
class ChapterCacheState {
  const ChapterCacheState({
    this.isCaching = false,
    this.cachedCount = 0,
    this.totalCount = 0,
  });

  final bool isCaching;
  final int cachedCount;
  final int totalCount;

  bool get isComplete => totalCount > 0 && cachedCount >= totalCount;
}

/// 整章后台空闲缓存管理器：在播放空闲时逐句合成并存盘，礼让前台实时任务。
class ChapterCacheManager {
  final ValueNotifier<ChapterCacheState> notifier =
      ValueNotifier<ChapterCacheState>(const ChapterCacheState());

  /// 已开启整章离线缓存的章节，清理时保留其文件。
  ///
  /// 用记录（record）而不是拼 `'bookId_chapter'` 字符串：bookId 本身可能含
  /// 下划线，字符串拼接无法可靠反解，按书过滤时会张冠李戴。
  final Set<({String bookId, int chapterIndex})> _offlineChapters =
      <({String bookId, int chapterIndex})>{};

  int _cacheEpoch = 0;

  bool isChapterProtected(String bookId, int chapterIndex) =>
      _offlineChapters.contains((bookId: bookId, chapterIndex: chapterIndex));

  /// 某本书下所有受保护的章节索引，供磁盘清理逻辑跳过。
  Set<int> protectedChaptersOf(String bookId) => _offlineChapters
      .where(
        (({String bookId, int chapterIndex}) mark) => mark.bookId == bookId,
      )
      .map((({String bookId, int chapterIndex}) mark) => mark.chapterIndex)
      .toSet();

  void clearProtectedChapters() => _offlineChapters.clear();

  /// 停止当前后台缓存循环。
  void stop() {
    _cacheEpoch++;
    final ChapterCacheState cur = notifier.value;
    if (cur.isCaching) {
      notifier.value = ChapterCacheState(
        isCaching: false,
        cachedCount: cur.cachedCount,
        totalCount: cur.totalCount,
      );
      debugPrint('[Cache] 已暂停整章后台缓存');
    }
  }

  /// 切章/换书/换音色时重置进度并作废旧后台任务。
  void reset(int totalSentences) {
    _cacheEpoch++;
    notifier.value = ChapterCacheState(
      isCaching: false,
      cachedCount: 0,
      totalCount: totalSentences,
    );
  }

  /// 空闲时逐句合成并缓存整章音频。
  Future<void> start({
    required String bookId,
    required int chapterIndex,
    required List<String> sentences,
    required bool Function() isForegroundBusy,
    required bool Function() isStillValid,
    required Future<String> Function(int index) synthesizeSentence,
    required void Function(int index, String path) onCached,
  }) async {
    if (sentences.isEmpty || notifier.value.isCaching) return;

    final int myEpoch = ++_cacheEpoch;
    final int total = sentences.length;
    _offlineChapters.add((bookId: bookId, chapterIndex: chapterIndex));
    notifier.value = ChapterCacheState(
      isCaching: true,
      cachedCount: 0,
      totalCount: total,
    );
    debugPrint('[Cache] 开始空闲后台缓存整章: 章$chapterIndex 共 $total 句');

    int done = 0;
    for (int i = 0; i < total; i++) {
      if (myEpoch != _cacheEpoch || !isStillValid()) return;

      // 前台有紧急合成任务时让路，绝不阻塞当前播放。
      while (isForegroundBusy()) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (myEpoch != _cacheEpoch || !isStillValid()) return;
      }

      try {
        final String path = await synthesizeSentence(i);
        if (myEpoch == _cacheEpoch && isStillValid()) {
          onCached(i, path);
        }
      } on TtsCancelledException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (myEpoch != _cacheEpoch) return;
      } on TtsBackgroundPausedException {
        // 切到后台时等待回到前台后重试当前句，不漏缓存也不误报失败。
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (myEpoch != _cacheEpoch || !isStillValid()) return;
        i--;
        continue;
      } on TtsEmptyAudioException {
        // 空音频跳过计数
      } catch (e) {
        debugPrint('[Cache] 后台缓存句$i 失败（跳过）: $e');
      }

      done++;
      if (myEpoch == _cacheEpoch) {
        notifier.value = ChapterCacheState(
          isCaching: i < total - 1,
          cachedCount: done,
          totalCount: total,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    if (myEpoch == _cacheEpoch) {
      debugPrint('[Cache] 整章后台缓存完成: 章$chapterIndex ($done/$total)');
    }
  }

  void dispose() {
    _cacheEpoch++;
    _offlineChapters.clear();
    notifier.dispose();
  }
}
