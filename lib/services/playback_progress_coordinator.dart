import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/playback_progress.dart';
import 'storage_service.dart';

/// 断点保存协调器：负责构建带时间戳的 [PlaybackProgress] 并串行落盘。
class PlaybackProgressCoordinator {
  PlaybackProgressCoordinator({
    StorageService? storage,
    Future<void> Function(PlaybackProgress progress)? saveProgress,
  })  : _storage = storage ?? StorageService.instance,
        _saveProgress = saveProgress;

  final StorageService _storage;
  final Future<void> Function(PlaybackProgress progress)? _saveProgress;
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
  Future<void> save(
    PlaybackProgress progress, {
    bool Function()? isStillValid,
  }) {
    // 未加载任何书时 bookId 为空，写进去只会污染 'progress_' 这种无效 key。
    if (progress.bookId.isEmpty) return Future<void>.value();
    _pendingWrite = _pendingWrite.catchError((Object _) {}).then((_) async {
      if (isStillValid?.call() == false) return;
      if (_saveProgress != null) {
        await _saveProgress(progress);
      } else {
        await _storage.saveProgress(progress);
      }
      // A queued disk write may finish after a chapter/book switch. The
      // storage layer cannot undo it, but the coordinator must not treat that
      // stale completion as current or enqueue follow-up state changes.
      if (isStillValid?.call() == false) return;
      debugPrint(
        '[Audio] 断点已保存: 章${progress.chapterIndex} 句${progress.sentenceIndex}',
      );
    });
    return _pendingWrite;
  }
}
