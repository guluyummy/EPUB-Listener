import 'dart:io';

import 'package:epub_listener/services/wav_cache_coordinator.dart';
import 'package:epub_listener/services/wav_cache_naming.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// P0-1 回归测试。
///
/// 曾经写盘端与统计端各写一份缓存键（统计端漏 `engineType`、speed 写死 1.0），
/// 导致算出的文件名永不相等 —— 「整章缓存进度」恒为 0/N。
/// 这里用写盘端的同一个函数造文件，再让统计端去数：数不出来就说明又分叉了。
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wav_cache_test');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// 按写盘端规则落一个「有效」WAV（长度 > 44 字节头）。
  Future<void> writeWav({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required String engineType,
    required String text,
    required int speakerId,
    required double speed,
    int bytes = 100,
  }) async {
    final String name = WavCacheNaming.fileNameOf(
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
      engineType: engineType,
      text: text,
      speakerId: speakerId,
      speed: speed,
    );
    await File(p.join(dir.path, name)).writeAsBytes(List<int>.filled(bytes, 7));
  }

  Future<int> count({
    String bookId = 'book1',
    int chapterIndex = 0,
    required List<String> sentences,
    int speakerId = 3,
    String engineType = 'kokoro',
    double speed = 1.0,
  }) =>
      WavCacheCoordinator.countInDir(
        dir,
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentences: sentences,
        speakerId: speakerId,
        engineType: engineType,
        speed: speed,
        isStillValid: () => true,
      );

  const List<String> sentences = <String>['第一句。', '第二句。', '第三句。'];

  test('写盘端落下的文件必须能被统计端数到（同源）', () async {
    for (int i = 0; i < sentences.length; i++) {
      await writeWav(
        bookId: 'book1',
        chapterIndex: 0,
        sentenceIndex: i,
        engineType: 'kokoro',
        text: sentences[i],
        speakerId: 3,
        speed: 1.0,
      );
    }

    expect(await count(sentences: sentences), sentences.length);
  });

  test('部分命中只数命中部分', () async {
    await writeWav(
      bookId: 'book1',
      chapterIndex: 0,
      sentenceIndex: 1,
      engineType: 'kokoro',
      text: sentences[1],
      speakerId: 3,
      speed: 1.0,
    );

    expect(await count(sentences: sentences), 1);
  });

  test('空目录返回 0', () async {
    expect(await count(sentences: sentences), 0);
  });

  test('只有 WAV 头（44 字节）视为无效缓存', () async {
    await writeWav(
      bookId: 'book1',
      chapterIndex: 0,
      sentenceIndex: 0,
      engineType: 'kokoro',
      text: sentences[0],
      speakerId: 3,
      speed: 1.0,
      bytes: 44,
    );

    expect(await count(sentences: sentences), 0);
  });

  test('换音色后旧文件不算命中（避免串音色）', () async {
    for (int i = 0; i < sentences.length; i++) {
      await writeWav(
        bookId: 'book1',
        chapterIndex: 0,
        sentenceIndex: i,
        engineType: 'kokoro',
        text: sentences[i],
        speakerId: 3,
        speed: 1.0,
      );
    }

    expect(await count(sentences: sentences, speakerId: 4), 0);
  });

  test('换引擎（kokoro → matcha）后不算命中', () async {
    for (int i = 0; i < sentences.length; i++) {
      await writeWav(
        bookId: 'book1',
        chapterIndex: 0,
        sentenceIndex: i,
        engineType: 'kokoro',
        text: sentences[i],
        speakerId: 3,
        speed: 1.0,
      );
    }

    expect(await count(sentences: sentences, engineType: 'matcha'), 0);
  });

  test('isStillValid 失效时立即返回 0', () async {
    await writeWav(
      bookId: 'book1',
      chapterIndex: 0,
      sentenceIndex: 0,
      engineType: 'kokoro',
      text: sentences[0],
      speakerId: 3,
      speed: 1.0,
    );

    final int cached = await WavCacheCoordinator.countInDir(
      dir,
      bookId: 'book1',
      chapterIndex: 0,
      sentences: sentences,
      speakerId: 3,
      engineType: 'kokoro',
      isStillValid: () => false,
    );
    expect(cached, 0);
  });
}
