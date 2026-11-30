import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/path_util.dart';

/// WAV 缓存文件命名的**唯一实现**。
///
/// 写盘端（`TtsIsolateService.wavPathFor`）与统计端
/// （`WavCacheCoordinator.countDiskCachedSentences`）必须走同一套规则。
///
/// 这里曾经两处各写一份字符串拼接，统计端漏了 `engineType` 前缀且把 speed
/// 写死成 `1.0`，导致算出的哈希与真实文件名永不相等 —— 表现就是「整章缓存
/// 进度」永远显示 0/N，而磁盘上其实已经缓存满。改动此文件前请先看
/// `test/services/wav_cache_naming_test.dart` 里的金标准断言。
class WavCacheNaming {
  WavCacheNaming._();

  /// 缓存键：引擎 + 文本 + 音色 + 语速。
  ///
  /// 音色与语速必须混入：换音色后同一句的音频内容不同，若共用文件名会让
  /// 新音频覆盖旧的，切回原音色时反而播放错误音频。
  ///
  /// **格式一经发布不要修改**，否则全部已有磁盘缓存失效（旧文件要等 7 天
  /// 过期清理才会消失）。
  static String keyOf({
    required String engineType,
    required String text,
    required int speakerId,
    required double speed,
  }) =>
      '$engineType|$text|sid=$speakerId|speed=$speed';

  /// 缓存文件名：`<安全 bookId>_<chapter>_<sentence>_<hash>.wav`。
  ///
  /// 文件名里带 chapter/sentence 是为了让清理逻辑能只靠文件名定位（不必读
  /// 文件内容）；带 hash 是为了让文本或音色变化时自动落到新文件。
  static String fileNameOf({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required String engineType,
    required String text,
    required int speakerId,
    required double speed,
  }) {
    final String hash = keyOf(
      engineType: engineType,
      text: text,
      speakerId: speakerId,
      speed: speed,
    ).hashCode.toUnsigned(32).toRadixString(16);
    final String safeBookId = PathUtil.sanitize(bookId);
    return '${safeBookId}_${chapterIndex}_${sentenceIndex}_$hash.wav';
  }

  /// 缓存文件的绝对路径。
  static Future<String> pathOf({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required String engineType,
    required String text,
    required int speakerId,
    required double speed,
  }) async {
    final Directory dir = await PathUtil.ttsCacheDir(subDir: 'wav');
    return p.join(
      dir.path,
      fileNameOf(
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: sentenceIndex,
        engineType: engineType,
        text: text,
        speakerId: speakerId,
        speed: speed,
      ),
    );
  }
}
