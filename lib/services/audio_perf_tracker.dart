import 'dart:io';

import 'package:audio_service/audio_service.dart';

import '../models/book.dart';
import '../models/sentence_unit.dart';

/// 实时 TTS 合成速率快照（用于浮窗展示）。
class TtsPerfStats {
  const TtsPerfStats({
    required this.tokensPerSec,
    required this.durationMs,
    required this.charCount,
    this.memoryMb = 0,
  });

  final double tokensPerSec;
  final int durationMs;
  final int charCount;
  final int memoryMb;
}

/// 听书性能统计与系统媒资队列构建辅助工具。
class AudioPerfTracker {
  AudioPerfTracker._();

  static TtsPerfStats? buildSample(int chars, int durationMs) {
    if (chars <= 0 || durationMs <= 0) return null;
    return TtsPerfStats(
      tokensPerSec: chars * 1000.0 / durationMs,
      durationMs: durationMs,
      charCount: chars,
      memoryMb: (ProcessInfo.currentRss / (1024 * 1024)).round(),
    );
  }

  static List<MediaItem> buildMediaQueue({
    required Book book,
    required int chapterIndex,
    required List<SentenceUnit> sentences,
  }) {
    final String title = book.title;
    final List<MediaItem> items = <MediaItem>[];
    for (int i = 0; i < sentences.length; i++) {
      final String text = sentences[i].displayText;
      items.add(
        MediaItem(
          id: '${book.id}_${chapterIndex}_$i',
          title: text.length > 40 ? '${text.substring(0, 40)}…' : text,
          album: title,
          artUri: null,
          extras: <String, dynamic>{'chapterIndex': chapterIndex},
        ),
      );
    }
    return items;
  }
}
