import 'dart:async';
import 'dart:io';

import 'package:epub_listener/services/tts_isolate_service.dart';
import 'package:epub_listener/services/tts_wav_cache.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel =
      MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  const TtsRequest request = TtsRequest(text: '测试', speakerId: 0, speed: 1);

  Future<String> pathFor(int sentence) => TtsIsolateService.wavPathFor(
        request: request,
        bookId: 'book',
        chapterIndex: 0,
        sentenceIndex: sentence,
      );

  Future<String> write({
    int sentence = 0,
    required Future<TtsResult> Function() synthesize,
    void Function()? ensureCurrent,
  }) =>
      TtsWavCache().synthesizeToWav(
        request: request,
        bookId: 'book',
        chapterIndex: 0,
        sentenceIndex: sentence,
        synthesize: synthesize,
        ensureCurrent: ensureCurrent ?? () {},
      );

  TtsResult audio([int size = 46]) => TtsResult(
        text: request.text,
        wavBytes: Uint8List(size),
        sampleRate: 16000,
        durationMs: 1,
      );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tts_cache_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  test('完整写入后命中缓存，公共静态统计与清理可用', () async {
    final String path = await write(synthesize: () async => audio());
    expect(path, await pathFor(0));
    expect(await File(path).length(), 46);
    expect(await write(synthesize: () => throw StateError('cache miss')), path);
    expect(await TtsIsolateService.getCacheStats(), (count: 1, bytes: 46));
    expect(
      await TtsIsolateService.cleanupBefore(
        bookId: 'book',
        chapterIndex: 0,
        beforeIndex: 1,
        protectedChapters: <int>{0},
      ),
      0,
    );
    expect(
      await TtsIsolateService.cleanupBefore(
        bookId: 'book',
        chapterIndex: 0,
        beforeIndex: 1,
      ),
      1,
    );
    expect(await TtsIsolateService.getCacheStats(), (count: 0, bytes: 0));
  });

  test('空音频不写入文件', () async {
    await expectLater(write(synthesize: () async => audio(44)),
        throwsA(isA<TtsEmptyAudioException>()));
    expect(await File(await pathFor(0)).exists(), isFalse);
  });

  test('等待合成期间代次失效，旧音频不能发布到磁盘', () async {
    final Completer<TtsResult> result = Completer<TtsResult>();
    final Completer<void> started = Completer<void>();
    bool valid = true;
    final Future<String> pending = write(
      synthesize: () {
        started.complete();
        return result.future;
      },
      ensureCurrent: () {
        if (!valid) throw StateError('stale');
      },
    );
    final Future<void> failed = expectLater(pending, throwsStateError);
    await started.future;
    valid = false;
    result.complete(audio());
    await failed;
    expect(await File(await pathFor(0)).exists(), isFalse);
  });

  test('临时文件写入后代次失效会清理临时文件', () async {
    int checks = 0;
    await expectLater(
      write(
        synthesize: () async => audio(),
        ensureCurrent: () {
          if (++checks == 4) throw StateError('stale during write');
        },
      ),
      throwsStateError,
    );
    final Directory cache = File(await pathFor(0)).parent;
    expect(await cache.list().toList(), isEmpty);
  });

  test('过期清理仍通过公共静态入口执行', () async {
    final String path = await write(synthesize: () async => audio());
    await File(path).setLastModified(DateTime(2000));
    expect(await TtsIsolateService.cleanStaleCache(), 1);
  });
}
