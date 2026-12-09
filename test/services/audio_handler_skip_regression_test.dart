import 'dart:async';
import 'dart:io';

import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/models/playback_progress.dart';
import 'package:epub_listener/services/audio_handler.dart';
import 'package:epub_listener/services/playback_progress_coordinator.dart';
import 'package:epub_listener/services/tts_isolate_service.dart';
import 'package:epub_listener/services/wav_cache_naming.dart';
import 'package:epub_listener/utils/wav_util.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  _FakeAudioPlayer({this.onStopEmitCompleted = false});

  final bool onStopEmitCompleted;
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();

  ProcessingState _processingState = ProcessingState.idle;
  bool _playing = false;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  ProcessingState get processingState => _processingState;

  @override
  bool get playing => _playing;

  @override
  Duration get position => Duration.zero;

  @override
  Duration? get duration => const Duration(seconds: 2);

  void emitCompleted() {
    _processingState = ProcessingState.completed;
    _playing = true;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<Duration?> setFilePath(
    String filePath, {
    bool preload = true,
    Duration? initialPosition,
    dynamic tag,
  }) async {
    _processingState = ProcessingState.ready;
    _playing = false;
    _stateController.add(PlayerState(_playing, _processingState));
    return const Duration(seconds: 2);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> play() async {
    _playing = true;
    _processingState = ProcessingState.ready;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<void> stop() async {
    if (onStopEmitCompleted) {
      emitCompleted();
    }
    _playing = false;
    _processingState = ProcessingState.idle;
    _stateController.add(PlayerState(_playing, _processingState));
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _durationController.close();
  }
}

class _FakeTtsIsolateService extends Fake implements TtsIsolateService {
  _FakeTtsIsolateService(this.wavPath);

  final String wavPath;

  @override
  bool get isInitialized => true;

  @override
  int get numSpeakers => 1;

  @override
  void Function(int chars, int durationMs)? onPerfSample;

  @override
  void cancelPending() {}

  @override
  AudioCacheProfile cacheProfile({
    required int speakerId,
    required double speed,
    required AudioDenoiseLevel denoise,
    String engineType = 'matcha',
  }) =>
      (
        engine: engineType,
        speaker: speakerId,
        speed: speed,
        variant: <String>[denoise.name],
        extension: 'wav',
      );

  @override
  Future<String> synthesizeToWav({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    bool highPriority = false,
  }) async =>
      wavPath;

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late String wavPath;

  const MethodChannel pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audio_skip_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (MethodCall call) async {
      return tempDir.path;
    });
    final File wav = File('${tempDir.path}/dummy.wav');
    await wav.writeAsBytes(List<int>.filled(100, 0), flush: true);
    wavPath = wav.path;
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Book makeBook() => Book(
        id: 'test-book',
        title: '测试书',
        author: '作者',
        filePath: '/tmp/test.epub',
        chapters: <Chapter>[
          Chapter(title: '第1章', index: 0),
        ],
      );

  test('jumpToSentence does not skip target when stop emits completed', () async {
    final _FakeAudioPlayer playerA =
        _FakeAudioPlayer(onStopEmitCompleted: true);
    final _FakeAudioPlayer playerB =
        _FakeAudioPlayer(onStopEmitCompleted: true);
    final BookAudioHandler handler = BookAudioHandler(
      ttsService: _FakeTtsIsolateService(wavPath),
      player: playerA,
      standbyPlayer: playerB,
      progressCoordinator: PlaybackProgressCoordinator(
        saveProgress: (PlaybackProgress _) async {},
      ),
    );
    addTearDown(handler.disposeResources);

    await handler.loadBook(
      book: makeBook(),
      sentences: const <String>['第一句', '第二句', '第三句', '第四句'],
      chapterIndex: 0,
      sentenceIndex: 0,
      resume: null,
    );
    // Wait > 400ms so _playStartedAt passes the residual-event guard.
    await Future<void>.delayed(const Duration(milliseconds: 450));

    await handler.jumpToSentence(2);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(handler.currentSentenceIndex, 2);
  });

  test('pause then play preserves auto-advance without stopping', () async {
    final _FakeAudioPlayer playerA = _FakeAudioPlayer();
    final _FakeAudioPlayer playerB = _FakeAudioPlayer();
    final BookAudioHandler handler = BookAudioHandler(
      ttsService: _FakeTtsIsolateService(wavPath),
      player: playerA,
      standbyPlayer: playerB,
      progressCoordinator: PlaybackProgressCoordinator(
        saveProgress: (PlaybackProgress _) async {},
      ),
    );
    addTearDown(handler.disposeResources);

    await handler.loadBook(
      book: makeBook(),
      sentences: const <String>['第一句', '第二句', '第三句'],
      chapterIndex: 0,
      sentenceIndex: 0,
      resume: null,
    );
    await handler.pause();
    await handler.play();
    await Future<void>.delayed(const Duration(milliseconds: 450));

    playerA.emitCompleted();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(handler.currentSentenceIndex, 1);
  });
}
