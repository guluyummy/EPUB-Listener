import 'dart:async';
import 'dart:io';

import 'package:epub_listener/services/dual_player_controller.dart';
import 'package:epub_listener/services/sentence_audio_preparer.dart';
import 'package:epub_listener/services/tts_types.dart';
import 'package:epub_listener/services/wav_cache_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

class _Players implements DualPlayerController {
  bool preloaded = false;
  final List<String> sources = <String>[];

  @override
  Future<bool> trySwitchToPreloaded(
          {required int chapterIndex,
          required int sentenceIndex,
          required bool Function() isEpochValid}) async =>
      preloaded;

  @override
  void clearPreload() {}

  @override
  Future<void> setFilePath(String path, {bool Function()? isStillValid}) async {
    sources.add(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('预加载命中时不重复合成或切源', () async {
    final _Players players = _Players()..preloaded = true;
    final SentenceAudioPreparer preparer = SentenceAudioPreparer(
      players: players,
      cache: WavCacheCoordinator(),
    );
    await preparer.prepare(
      chapterIndex: 0,
      sentenceIndex: 0,
      isStillValid: () => true,
      synthesize: () async => throw StateError('不应合成'),
      beforeSetSource: () => fail('不应重新切源'),
    );
    expect(players.sources, isEmpty);
  });

  test('短暂网络失败后重试并加载音源', () async {
    final Directory temp =
        await Directory.systemTemp.createTemp('preparer_test_');
    addTearDown(() => temp.delete(recursive: true));
    final File wav =
        await File('${temp.path}/audio.wav').writeAsBytes(<int>[1]);
    final _Players players = _Players();
    int attempts = 0;
    await SentenceAudioPreparer(players: players, cache: WavCacheCoordinator())
        .prepare(
      chapterIndex: 0,
      sentenceIndex: 0,
      isStillValid: () => true,
      synthesize: () async {
        if (++attempts == 1) throw const SocketException('暂时断网');
        return wav.path;
      },
      beforeSetSource: () {},
    );
    expect(attempts, 2);
    expect(players.sources, <String>[wav.path]);
  });

  test('任务取消后不重试、不加载旧音源', () async {
    final _Players players = _Players();
    final Completer<String> pending = Completer<String>();
    bool valid = true;
    final Future<void> task = SentenceAudioPreparer(
      players: players,
      cache: WavCacheCoordinator(),
    ).prepare(
      chapterIndex: 0,
      sentenceIndex: 0,
      isStillValid: () => valid,
      synthesize: () => pending.future,
      beforeSetSource: () {},
    );
    final Future<void> expectation =
        expectLater(task, throwsA(isA<TtsCancelledException>()));
    await Future<void>.delayed(Duration.zero);
    valid = false;
    pending.complete('/old.wav');
    await expectation;
    expect(players.sources, isEmpty);
  });

  test('配置错误直接传播', () async {
    int attempts = 0;
    await expectLater(
        SentenceAudioPreparer(
          players: _Players(),
          cache: WavCacheCoordinator(),
        ).prepare(
          chapterIndex: 0,
          sentenceIndex: 0,
          isStillValid: () => true,
          synthesize: () async {
            attempts++;
            throw StateError('模型未配置');
          },
          beforeSetSource: () {},
        ),
        throwsStateError);
    expect(attempts, 1);
  });
}
