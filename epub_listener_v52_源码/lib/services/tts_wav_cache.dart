import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../utils/path_util.dart';
import 'tts_types.dart';
import 'wav_cache_naming.dart';

/// WAV 磁盘命中、写入、统计与清理。
class TtsWavCache {
  static int _writeSequence = 0;

  /// 计算某句对应的 WAV 缓存路径（确定性命名，便于磁盘命中检查）。
  ///
  /// 命名规则统一由 [WavCacheNaming] 提供，禁止在此另写一份字符串拼接 ——
  /// 统计端 `WavCacheCoordinator.countDiskCachedSentences` 用的是同一个函数，
  /// 两处一旦分叉，「已缓存 N/M」就会永远算错。
  static Future<String> wavPathFor({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
  }) =>
      WavCacheNaming.pathOf(
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: sentenceIndex,
        engineType: request.engineType,
        text: request.text,
        speakerId: request.speakerId,
        speed: request.speed,
      );

  /// 合成并写入 WAV 缓存（返回绝对路径）。
  ///
  /// 写盘前校验所属引擎代次，避免关闭或重载后发布旧结果。
  Future<String> synthesizeToWav({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required Future<TtsResult> Function() synthesize,
    required void Function() ensureCurrent,
  }) async {
    final String path = await wavPathFor(
      request: request,
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
    );
    ensureCurrent();
    final File file = File(path);
    if (await file.exists() && await file.length() > 44) {
      ensureCurrent();
      return path;
    }
    ensureCurrent();
    final TtsResult result = await synthesize();
    ensureCurrent();
    if (result.isEmpty || result.sampleRate <= 0) {
      throw TtsEmptyAudioException(request.text);
    }

    // 只发布完整文件，旧代任务即使已开始写盘也不能覆盖新缓存。
    final File temporary = File('$path.${_writeSequence++}.tmp');
    try {
      await temporary.writeAsBytes(result.wavBytes, flush: true);
      ensureCurrent();
      temporary.renameSync(path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    return path;
  }

  /// 统计当前 WAV 缓存文件数与总字节数。
  static Future<({int count, int bytes})> getCacheStats() async {
    final Directory wavDir = await PathUtil.ttsCacheDir(subDir: 'wav');
    int count = 0;
    int bytes = 0;
    await for (final FileSystemEntity entity in wavDir.list()) {
      if (entity is File && entity.path.endsWith('.wav')) {
        try {
          bytes += await entity.length();
          count++;
        } on FileSystemException {
          // 忽略并发删除
        }
      }
    }
    return (count: count, bytes: bytes);
  }

  /// App 启动时清理过期 WAV 缓存（保留 7 天内已缓存文件以支持跨启动复用）。
  static Future<int> cleanStaleCache({
    Duration maxAge = const Duration(days: 7),
  }) async {
    final Directory wavDir = await PathUtil.ttsCacheDir(subDir: 'wav');
    final DateTime cutoff = DateTime.now().subtract(maxAge);
    int count = 0;
    await for (final FileSystemEntity entity in wavDir.list()) {
      if (entity is File && entity.path.endsWith('.wav')) {
        try {
          final FileStat stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
            count++;
          }
        } on FileSystemException {
          // 忽略并发删除或占用
        }
      }
    }
    debugPrint('[TTS] 启动清理过期缓存: $count 个文件');
    return count;
  }

  /// 清理已播放过的旧 WAV（句索引小于 beforeIndex）。
  ///
  /// [protectedChapters] 内的章节整章跳过（用户主动「缓存整章」的内容）。
  static Future<int> cleanupBefore({
    required String bookId,
    required int chapterIndex,
    required int beforeIndex,
    Set<int> protectedChapters = const <int>{},
  }) async {
    final Directory wavDir = await PathUtil.ttsCacheDir(subDir: 'wav');
    final String safeBookId = PathUtil.sanitize(bookId);
    final RegExp pattern =
        RegExp('^${RegExp.escape(safeBookId)}_(\\d+)_(\\d+)_');
    int removed = 0;

    await for (final FileSystemEntity entity in wavDir.list()) {
      if (entity is! File) continue;
      final RegExpMatch? match = pattern.firstMatch(p.basename(entity.path));
      if (match == null) continue;
      final int chapter = int.tryParse(match.group(1) ?? '') ?? -1;
      final int sentence = int.tryParse(match.group(2) ?? '') ?? -1;
      if (protectedChapters.contains(chapter)) continue;
      if (chapter < chapterIndex ||
          (chapter == chapterIndex && sentence < beforeIndex)) {
        try {
          await entity.delete();
          removed++;
        } on FileSystemException {
          debugPrint('[TTS] 文件占用，跳过清理: ${entity.path}');
        }
      }
    }
    return removed;
  }
}
