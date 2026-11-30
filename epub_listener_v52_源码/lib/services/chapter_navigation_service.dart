import 'dart:async';
import 'dart:io';

import '../models/book.dart';
import 'tts_types.dart';

class ChapterLoadException implements Exception {
  const ChapterLoadException(this.chapterIndex, this.cause);

  final int chapterIndex;
  final Object cause;

  @override
  String toString() => '第 ${chapterIndex + 1} 章加载失败，请重试或手动选择章节。$cause';
}

class LoadedChapter {
  const LoadedChapter(this.index, this.sentences);

  final int index;
  final List<String> sentences;
}

/// 查找下一章有效正文。空章可跳过，读取失败保留错误供播放层处理。
class ChapterNavigationService {
  const ChapterNavigationService({
    this.retryDelay = const Duration(milliseconds: 250),
  });

  final Duration retryDelay;

  Future<LoadedChapter?> loadNext({
    required Book book,
    required int afterChapter,
    required Future<List<String>> Function(Book, int) loader,
    required bool Function() isStillValid,
  }) async {
    for (int index = afterChapter + 1; index < book.chapters.length; index++) {
      final List<String> sentences =
          await _load(book, index, loader, isStillValid);
      if (!isStillValid()) throw const TtsCancelledException();
      if (sentences.isNotEmpty) return LoadedChapter(index, sentences);
    }
    return null;
  }

  Future<List<String>> _load(
    Book book,
    int index,
    Future<List<String>> Function(Book, int) loader,
    bool Function() isStillValid,
  ) async {
    for (int attempt = 0;; attempt++) {
      if (!isStillValid()) throw const TtsCancelledException();
      try {
        return await loader(book, index);
      } on TtsCancelledException {
        rethrow;
      } catch (error) {
        if (!isStillValid()) throw const TtsCancelledException();
        final bool retryable = error is FileSystemException ||
            error is SocketException ||
            error is TimeoutException;
        if (!retryable || attempt >= 1) {
          throw ChapterLoadException(index, error);
        }
        await Future<void>.delayed(retryDelay);
      }
    }
  }
}
