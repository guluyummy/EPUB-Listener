import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../utils/app_constants.dart';
import '../utils/path_util.dart';
import '../utils/window_util.dart';
import 'tts_isolate_service.dart';
import 'wav_cache_naming.dart';

/// 音频缓存与预合成协调器：管理路径索引、Future 去重、滑动窗口预合成与磁盘清理。
class WavCacheCoordinator {
  final Map<String, String> _wavPaths = <String, String>{};
  final Map<String, Future<String>> _inFlightTasks = <String, Future<String>>{};
  int _sentencesSinceDiskCleanup = 0;

  bool get hasInFlight => _inFlightTasks.isNotEmpty;

  String keyFor(int chapterIndex, int sentenceIndex) =>
      '${chapterIndex}_$sentenceIndex';

  Future<String?> getCachedPath(int chapterIndex, int sentenceIndex) async {
    final String? cached = _wavPaths[keyFor(chapterIndex, sentenceIndex)];
    if (cached != null && await File(cached).exists()) return cached;
    return null;
  }

  Future<String>? getInFlightTask(int chapterIndex, int sentenceIndex) =>
      _inFlightTasks[keyFor(chapterIndex, sentenceIndex)];

  void removeKey(int chapterIndex, int sentenceIndex) {
    _wavPaths.remove(keyFor(chapterIndex, sentenceIndex));
  }

  void clearMemory() {
    _wavPaths.clear();
    _inFlightTasks.clear();
    _sentencesSinceDiskCleanup = 0;
  }

  void cancelInFlight() {
    _inFlightTasks.clear();
  }

  void recordPath(int chapterIndex, int sentenceIndex, String path) {
    _wavPaths[keyFor(chapterIndex, sentenceIndex)] = path;
    _evictOverflow();
  }

  /// 确保第 [index] 句有可用 WAV（命中缓存或复用进行中 Future，否则新起合成）。
  Future<String> ensureWav({
    required int chapterIndex,
    required int index,
    required bool Function() isStillValid,
    required Future<String> Function() synthesize,
  }) async {
    final String? cached = await getCachedPath(chapterIndex, index);
    if (cached != null) return cached;

    final String key = keyFor(chapterIndex, index);
    final Future<String>? pending = _inFlightTasks[key];
    if (pending != null) {
      debugPrint('[Audio] 复用预合成中任务: 句$index');
      final String path = await pending;
      if (isStillValid()) recordPath(chapterIndex, index, path);
      return path;
    }

    debugPrint('[Audio] WAV 未命中，合成句$index');
    final Future<String> task = synthesize();
    _inFlightTasks[key] = task;
    try {
      final String path = await task;
      if (isStillValid()) recordPath(chapterIndex, index, path);
      return path;
    } finally {
      if (identical(_inFlightTasks[key], task)) {
        _inFlightTasks.remove(key);
      }
    }
  }

  /// 预合成动态缓冲水位：至少覆盖 N+basePrefetchWindow 句，若累计字数不足则继续向前预合成。
  Future<void> prefetchAhead({
    required int currentIndex,
    required int total,
    required int chapterIndex,
    required bool Function() isStillValid,
    required Future<String> Function(int index) synthesizeIndex,
    int Function(int index)? sentenceLength,
    int? basePrefetchWindow,
    int minCharBuffer = 200,
    int maxPrefetchWindow = 12,
    bool sequential = false,
  }) async {
    final List<int> targets = List<int>.of(
      WindowUtil.prefetchIndexes(
        currentIndex: currentIndex,
        total: total,
        prefetchWindow: basePrefetchWindow ?? AppConstants.ttsPrefetchWindow,
      ),
    );
    if (sentenceLength != null && targets.isNotEmpty) {
      int bufferedChars = 0;
      for (final int idx in targets) {
        bufferedChars += sentenceLength(idx);
      }
      int nextIdx = targets.last + 1;
      while (bufferedChars < minCharBuffer &&
          nextIdx < total &&
          targets.length < maxPrefetchWindow) {
        targets.add(nextIdx);
        bufferedChars += sentenceLength(nextIdx);
        nextIdx++;
      }
    }
    if (sequential) {
      for (final int index in targets) {
        if (!isStillValid()) return;
        await _prefetchOne(
          chapterIndex: chapterIndex,
          index: index,
          isStillValid: isStillValid,
          synthesizeIndex: synthesizeIndex,
        );
      }
      return;
    }
    await Future.wait<void>(
      targets.map(
        (int index) => _prefetchOne(
          chapterIndex: chapterIndex,
          index: index,
          isStillValid: isStillValid,
          synthesizeIndex: synthesizeIndex,
        ),
      ),
      eagerError: false,
    );
  }

  Future<void> _prefetchOne({
    required int chapterIndex,
    required int index,
    required bool Function() isStillValid,
    required Future<String> Function(int index) synthesizeIndex,
  }) async {
    if (!isStillValid()) return;
    final String key = keyFor(chapterIndex, index);
    if (_wavPaths.containsKey(key) || _inFlightTasks.containsKey(key)) return;

    final Future<String> task = synthesizeIndex(index);
    _inFlightTasks[key] = task;
    try {
      final String path = await task;
      if (!isStillValid()) return;
      recordPath(chapterIndex, index, path);
      debugPrint('[Audio] 预合成完成: 句$index');
    } on TtsCancelledException {
      debugPrint('[Audio] 预合成被抢占丢弃: 句$index');
    } on TtsBackgroundPausedException {
      debugPrint('[Audio] 切入后台，已安全挂起 GPU 预合成: 句$index');
    } on TtsEmptyAudioException catch (e) {
      debugPrint('[Audio] 预合成空音频（播放时将跳过）: 句$index $e');
    } catch (e) {
      if (isStillValid()) {
        debugPrint('[Audio] 预合成失败（跳过）: 句$index $e');
      }
    } finally {
      if (identical(_inFlightTasks[key], task)) {
        _inFlightTasks.remove(key);
      }
    }
  }

  /// 播完一句后清理内存索引与降频磁盘清理。
  Future<void> pruneAfterSentence({
    required String bookId,
    required int chapterIndex,
    required int currentIndex,
    required bool protectChapterDiskCache,
  }) async {
    final int keepFrom = WindowUtil.cleanupBeforeIndex(currentIndex);
    _wavPaths.removeWhere(
      (String key, String _) => WindowUtil.shouldPruneKey(
        key,
        chapterIndex: chapterIndex,
        keepFromSentence: keepFrom,
      ),
    );

    if (protectChapterDiskCache) return;

    _sentencesSinceDiskCleanup++;
    if (_sentencesSinceDiskCleanup < AppConstants.diskCleanupInterval) return;
    _sentencesSinceDiskCleanup = 0;

    try {
      final int removed = await TtsIsolateService.cleanupBefore(
        bookId: bookId,
        chapterIndex: chapterIndex,
        beforeIndex: keepFrom,
      );
      debugPrint('[Audio] 清理旧 WAV: $removed 个（保留句$keepFrom 及之后）');
    } catch (e) {
      debugPrint('[Audio] 清理旧 WAV 失败: $e');
    }
  }

  /// 切章/换书后清理其它章节遗留的 WAV。
  ///
  /// [protectedChapters] 里的章节是用户主动「缓存整章」过的，绝不能删 ——
  /// 否则花时间缓存好的离线章节会在下一次切章时被清空，功能自相矛盾。
  void purgeOtherChapters(
    String bookId,
    int keepChapter, {
    Set<int> protectedChapters = const <int>{},
  }) {
    unawaited(() async {
      try {
        final int removed = await TtsIsolateService.cleanupBefore(
          bookId: bookId,
          chapterIndex: keepChapter,
          beforeIndex: 0,
          protectedChapters: protectedChapters,
        );
        debugPrint('[Audio] 清理旧章节 WAV: $removed 个');
      } catch (e) {
        debugPrint('[Audio] 清理旧章节 WAV 失败: $e');
      }
    }());
  }

  /// 统计当前章已在磁盘缓存的句数。
  ///
  /// 文件名由 [WavCacheNaming.fileNameOf] 生成，与写盘端同源；
  /// 这里曾经自己拼一份 key（漏 engineType、speed 写死 1.0），
  /// 导致统计结果永远是 0。
  Future<int> countDiskCachedSentences({
    required String bookId,
    required int chapterIndex,
    required List<String> sentences,
    required int speakerId,
    required String engineType,
    double speed = 1.0,
    required bool Function() isStillValid,
  }) async {
    final Directory wavDir = await PathUtil.ttsCacheDir(subDir: 'wav');
    return countInDir(
      wavDir,
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentences: sentences,
      speakerId: speakerId,
      engineType: engineType,
      speed: speed,
      isStillValid: isStillValid,
    );
  }

  /// [countDiskCachedSentences] 的纯目录版本，便于单测直接喂临时目录。
  static Future<int> countInDir(
    Directory wavDir, {
    required String bookId,
    required int chapterIndex,
    required List<String> sentences,
    required int speakerId,
    required String engineType,
    double speed = 1.0,
    required bool Function() isStillValid,
  }) async {
    final List<Future<bool>> checks = <Future<bool>>[];
    for (int i = 0; i < sentences.length; i++) {
      if (!isStillValid()) return 0;
      final String fileName = WavCacheNaming.fileNameOf(
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: i,
        engineType: engineType,
        text: sentences[i],
        speakerId: speakerId,
        speed: speed,
      );
      checks.add(_hasAudio(p.join(wavDir.path, fileName)));
    }
    final List<bool> results = await Future.wait(checks);
    return results.where((bool hit) => hit).length;
  }

  /// 文件存在且长度超过 WAV 头（44 字节）才算有效缓存。
  static Future<bool> _hasAudio(String path) async {
    final File file = File(path);
    if (!await file.exists()) return false;
    return await file.length() > 44;
  }

  void _evictOverflow() {
    final int overflow = WindowUtil.overflowCount(
      length: _wavPaths.length,
      maxEntries: AppConstants.wavCacheMaxEntries,
    );
    if (overflow <= 0) return;
    final List<String> oldest =
        _wavPaths.keys.take(overflow).toList(growable: false);
    for (final String key in oldest) {
      _wavPaths.remove(key);
    }
    debugPrint('[Audio] WAV 索引超上限，淘汰 $overflow 条');
  }
}
