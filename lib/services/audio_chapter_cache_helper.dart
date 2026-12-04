import '../models/sentence_unit.dart';
import 'chapter_cache_manager.dart';
import 'tts_types.dart';
import 'wav_cache_coordinator.dart';
import 'wav_cache_naming.dart';

/// 整章后台缓存与磁盘进度扫描辅助器（从 BookAudioHandler 拆出以保持单文件精简）。
class AudioChapterCacheHelper {
  AudioChapterCacheHelper._();

  static Future<void> startChapterCache({
    required ChapterCacheManager cacheManager,
    required WavCacheCoordinator wavCache,
    required String bookId,
    required int targetChapter,
    required List<SentenceUnit> sentences,
    required bool Function() isForegroundBusy,
    required bool Function() isStillValid,
    required Future<String> Function(int index, String spokenText) synthesize,
  }) async {
    final List<String> spokenSentences =
        sentences.map((SentenceUnit u) => u.spokenText).toList(growable: false);

    await cacheManager.start(
      bookId: bookId,
      chapterIndex: targetChapter,
      sentences: spokenSentences,
      isForegroundBusy: isForegroundBusy,
      isStillValid: isStillValid,
      synthesizeSentence: (int i) async {
        final String? mem = await wavCache.getCachedPath(targetChapter, i);
        if (!isStillValid()) throw TtsCancelledException();
        if (mem != null) return mem;
        final Future<String>? pending =
            wavCache.getInFlightTask(targetChapter, i);
        if (pending != null) return pending;
        return synthesize(i, spokenSentences[i]);
      },
      onCached: (int i, String path) =>
          wavCache.recordPath(targetChapter, i, path),
    );
  }

  static Future<void> syncDiskCacheProgress({
    required ChapterCacheManager cacheManager,
    required WavCacheCoordinator wavCache,
    required String bookId,
    required int targetChapter,
    required List<SentenceUnit> sentences,
    required AudioCacheProfile profile,
    required bool Function() isStillValid,
  }) async {
    final int total = sentences.length;
    final int cached = await wavCache.countDiskCachedSentences(
      bookId: bookId,
      chapterIndex: targetChapter,
      sentences: sentences
          .map((SentenceUnit u) => u.spokenText)
          .toList(growable: false),
      profile: profile,
      isStillValid: isStillValid,
    );

    if (isStillValid() && !cacheManager.notifier.value.isCaching) {
      cacheManager.notifier.value = ChapterCacheState(
        isCaching: false,
        cachedCount: cached,
        totalCount: total,
      );
    }
  }
}
