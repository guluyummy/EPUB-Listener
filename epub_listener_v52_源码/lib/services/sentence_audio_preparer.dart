import 'dart:async';
import 'dart:io';

import 'dual_player_controller.dart';
import 'tts_types.dart';
import 'wav_cache_coordinator.dart';

/// 准备当前句的播放器音源，优先使用备用槽位，其次缓存与实时合成。
class SentenceAudioPreparer {
  SentenceAudioPreparer({required this.players, required this.cache});

  final DualPlayerController players;
  final WavCacheCoordinator cache;

  Future<void> prepare({
    required int chapterIndex,
    required int sentenceIndex,
    required bool Function() isStillValid,
    required Future<String> Function() synthesize,
    required void Function() beforeSetSource,
  }) async {
    _checkValid(isStillValid);
    final bool switched = await players.trySwitchToPreloaded(
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
      isEpochValid: isStillValid,
    );
    _checkValid(isStillValid);
    if (switched) return;

    players.clearPreload();
    final String path = await _ensureWav(
      chapterIndex,
      sentenceIndex,
      isStillValid,
      synthesize,
    );
    _checkValid(isStillValid);
    if (!await File(path).exists()) throw StateError('WAV 文件不存在: $path');
    _checkValid(isStillValid);
    beforeSetSource();
    await players.setFilePath(path, isStillValid: isStillValid);
    _checkValid(isStillValid);
  }

  Future<String> _ensureWav(
    int chapter,
    int index,
    bool Function() isStillValid,
    Future<String> Function() synthesize,
  ) async {
    for (int attempt = 0;; attempt++) {
      _checkValid(isStillValid);
      try {
        return await cache.ensureWav(
          chapterIndex: chapter,
          index: index,
          isStillValid: isStillValid,
          synthesize: synthesize,
        );
      } on TtsCancelledException {
        rethrow;
      } catch (error) {
        _checkValid(isStillValid);
        // 网络中断与超时最多重试一次。鉴权、模型和文本错误直接反馈。
        if (attempt >= 1 ||
            !(error is SocketException || error is TimeoutException)) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  void _checkValid(bool Function() isStillValid) {
    if (!isStillValid()) throw const TtsCancelledException();
  }
}
