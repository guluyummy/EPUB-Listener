import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/playback_progress.dart';
import 'storage_service.dart';

/// 断点保存协调器：负责构建带时间戳的 [PlaybackProgress] 并串行落盘。
class PlaybackProgressCoordinator {
  PlaybackProgressCoordinator({StorageService? storage})
      : _storage = storage ?? StorageService.instance;

  final StorageService _storage;
  Future<void> _pendingWrite = Future<void>.value();

  /// 根据当前播放上下文构建断点快照。
  PlaybackProgress buildSnapshot({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required double speed,
    required int speakerId,
  }) {
    return PlaybackProgress(
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
      speed: speed,
      speakerId: speakerId,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 立即串行保存断点，忽略未加载书籍时的空 `bookId`。
  Future<void> save(PlaybackProgress progress) {
    // 未加载任何书时 bookId 为空，写进去只会污染 'progress_' 这种无效 key。
    if (progress.bookId.isEmpty) return Future<void>.value();
    _pendingWrite = _pendingWrite.catchError((Object _) {}).then((_) async {
      await _storage.saveProgress(progress);
      debugPrint(
        '[Audio] 断点已保存: 章${progress.chapterIndex} 句${progress.sentenceIndex}',
      );
    });
    return _pendingWrite;
  }
}
