import 'dart:io';

import 'package:epub_listener/services/wav_cache_coordinator.dart';
import 'package:epub_listener/services/wav_cache_naming.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('writer and disk counter share the same profile and accept mp3',
      () async {
    final Directory dir = await Directory.systemTemp.createTemp('wav-cache-');
    addTearDown(() => dir.delete(recursive: true));
    const AudioCacheProfile profile = (
      engine: 'api',
      speaker: 0,
      speed: 1.0,
      variant: <String>['qwen', 'endpoint', 'model', 'voice'],
      extension: 'mp3',
    );
    final String name = WavCacheNaming.fileNameOf(
      bookId: 'book',
      chapterIndex: 2,
      sentenceIndex: 1,
      text: 'same sentence',
      profile: profile,
    );
    await File('${dir.path}/$name').writeAsBytes(List<int>.filled(65, 1));

    final int count = await WavCacheCoordinator.countInDir(
      dir,
      bookId: 'book',
      chapterIndex: 2,
      sentences: const <String>['other', 'same sentence'],
      profile: profile,
      isStillValid: () => true,
    );
    expect(count, 1);
  });

  test('disk scan ignores an invalidated epoch', () async {
    final Directory dir = await Directory.systemTemp.createTemp('wav-cache-');
    addTearDown(() => dir.delete(recursive: true));
    const AudioCacheProfile profile = (
      engine: 'matcha',
      speaker: 1,
      speed: 1.0,
      variant: <String>['denoise', 'model'],
      extension: 'wav',
    );
    final int count = await WavCacheCoordinator.countInDir(
      dir,
      bookId: 'book',
      chapterIndex: 0,
      sentences: const <String>['one'],
      profile: profile,
      isStillValid: () => false,
    );
    expect(count, 0);
  });
}
