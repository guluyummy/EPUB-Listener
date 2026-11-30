import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/kokoro_model_config.dart';
import 'tts_task_queue.dart';
import 'tts_types.dart';
import 'tts_wav_cache.dart';
import 'tts_worker.dart';

export '../models/kokoro_model_config.dart';
export 'tts_types.dart';

/// TTS 服务，协调引擎生命周期、优先级队列与 WAV 缓存。
class TtsIsolateService {
  TtsIsolateService() : _createWorker = TtsWorker.new;

  @visibleForTesting
  TtsIsolateService.withWorkerFactory(this._createWorker);

  final TtsWorker Function() _createWorker;
  TtsWorker? _worker;
  TtsTaskQueue? _queue;
  int _generation = 0;
  Future<void> _lifecycleChain = Future<void>.value();
  KokoroModelConfig? _loadedConfig;

  bool _initialized = false;
  int _sampleRate = 0;
  int _numSpeakers = 0;
  List<String> _speakerNames = const <String>[];
  String _epLabel = '';

  bool get isInitialized => _initialized;
  int get sampleRate => _sampleRate;
  int get numSpeakers => _numSpeakers;
  List<String> get speakerNames => _speakerNames;
  String get epLabel => _epLabel;

  /// 每次本地合成完成时回调真实推理字数与耗时。
  void Function(int charCount, int durationMs)? onPerfSample;

  /// 取消尚未运行的高优先级任务，保留后台缓存任务。
  void cancelPending() => _queue?.cancelPending();

  Future<T> _runLifecycle<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    _lifecycleChain = _lifecycleChain.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  bool _matches(KokoroModelConfig config) =>
      _initialized &&
      _loadedConfig?.engineType == config.engineType &&
      _loadedConfig?.modelDir == config.modelDir &&
      _loadedConfig?.matchaDir == config.matchaDir &&
      _loadedConfig?.numThreads == config.numThreads;

  void _invalidate() {
    _generation++;
    _initialized = false;
    _queue?.close(StateError('[TTS] 引擎已关闭或重载'));
    _queue = null;
  }

  void _ensureCurrent(int generation) {
    if (generation != _generation) {
      throw StateError('[TTS] 引擎已关闭或重载');
    }
  }

  /// 同目录、引擎与线程数复用，变化时关闭旧代引擎后重新加载。
  Future<void> initialize(KokoroModelConfig config) {
    if (_matches(config)) return Future<void>.value();
    // 已加载引擎立即停止接单。初始化请求本身仍按生命周期队列顺序执行。
    if (_initialized) _invalidate();
    return _runLifecycle(() async {
      if (_matches(config)) return;
      _invalidate();
      final int generation = _generation;
      await _disposeInternal();
      _ensureCurrent(generation);
      final List<String> missing = config.missingFiles();
      if (missing.isNotEmpty) throw MissingModelFilesException(missing);

      final TtsWorker worker = _createWorker();
      _worker = worker;
      try {
        final Map<String, dynamic> info = await worker.initialize(config);
        _ensureCurrent(generation);
        _sampleRate = info['sampleRate'] as int? ?? 0;
        _numSpeakers = info['numSpeakers'] as int? ?? 0;
        final List<dynamic>? names = info['speakerNames'] as List<dynamic>?;
        _speakerNames = names == null
            ? const <String>[]
            : List<String>.unmodifiable(names.map((dynamic e) => e.toString()));
        _epLabel = info['epLabel'] as String? ?? '';
        _loadedConfig = config;
        _queue = TtsTaskQueue();
        _initialized = true;
      } catch (_) {
        await _disposeInternal();
        rethrow;
      }
    });
  }

  Future<TtsResult> synthesize(
    TtsRequest request, {
    bool highPriority = true,
  }) async {
    final TtsWorker? worker = _worker;
    final TtsTaskQueue? queue = _queue;
    final int generation = _generation;
    if (!_initialized || worker == null || queue == null) {
      throw StateError('[TTS] 服务未初始化，请先调用 initialize()');
    }
    final Map<String, dynamic> map = await queue.add(
      () => worker.send<Map<String, dynamic>>(
        TtsWorkerCommand.synthesize,
        request.toMap(),
      ),
      highPriority: highPriority,
    );
    _ensureCurrent(generation);
    final TtsResult result = TtsResult.fromMap(map);
    final int chars = request.text.runes.length;
    if (chars > 0 && result.durationMs > 0) {
      onPerfSample?.call(chars, result.durationMs);
    }
    debugPrint('[TTS] 合成完成: ${request.text.length}字 / ${result.durationMs}ms');
    return result;
  }

  static Future<String> wavPathFor({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
  }) =>
      TtsWavCache.wavPathFor(
        request: request,
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: sentenceIndex,
      );

  Future<String> synthesizeToWav({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    bool highPriority = true,
  }) {
    final int generation = _generation;
    return TtsWavCache().synthesizeToWav(
      request: request,
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
      synthesize: () => synthesize(request, highPriority: highPriority),
      ensureCurrent: () => _ensureCurrent(generation),
    );
  }

  static Future<({int count, int bytes})> getCacheStats() =>
      TtsWavCache.getCacheStats();

  static Future<int> cleanStaleCache({
    Duration maxAge = const Duration(days: 7),
  }) =>
      TtsWavCache.cleanStaleCache(maxAge: maxAge);

  static Future<int> cleanupBefore({
    required String bookId,
    required int chapterIndex,
    required int beforeIndex,
    Set<int> protectedChapters = const <int>{},
  }) =>
      TtsWavCache.cleanupBefore(
        bookId: bookId,
        chapterIndex: chapterIndex,
        beforeIndex: beforeIndex,
        protectedChapters: protectedChapters,
      );

  Future<void> dispose() {
    _invalidate();
    return _runLifecycle(_disposeInternal);
  }

  Future<void> _disposeInternal() async {
    final TtsWorker? worker = _worker;
    _worker = null;
    _queue?.close(StateError('[TTS] 服务已关闭'));
    _queue = null;
    _initialized = false;
    _loadedConfig = null;
    _sampleRate = 0;
    _numSpeakers = 0;
    _speakerNames = const <String>[];
    _epLabel = '';
    await worker?.dispose();
  }
}
