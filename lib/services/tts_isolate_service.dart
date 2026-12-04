import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../models/kokoro_model_config.dart';
import '../utils/wav_util.dart';
import 'tts_types.dart';
import 'wav_cache_naming.dart';

export '../models/kokoro_model_config.dart';
export 'tts_types.dart';

/// Isolate 命令常量。
class _TtsCommand {
  static const String ready = '__ready__';
  static const String initialize = 'initialize';
  static const String synthesize = 'synthesize';
  static const String dispose = 'dispose';
  static const String error = 'error';
}

/// 预处理 Matcha 中英混排文本：
/// - 展开 `20%` 为 `百分之20`；
/// - 剥离英文所有格 `'s` / `’s` 并拆分连字符；
/// - 查词典表，将不在词典中的英文专有名词或全大写缩写拆成逐字母拼读，
///   并在英文单词两侧补空格避免与中文粘连成 OOV。
String _prepareMatchaText(String text, Set<String> knownEnglishWords) {
  String s = text.replaceAllMapped(
    RegExp(r'(\d+(?:\.\d+)?)\s*%'),
    (Match m) => '百分之${m.group(1)}',
  );
  s = s.replaceAll(RegExp(r"['’]s\b", caseSensitive: false), '');
  s = s.replaceAllMapped(
    RegExp(r'([A-Za-z])-([A-Za-z])'),
    (Match m) => '${m.group(1)} ${m.group(2)}',
  );
  s = s.replaceAllMapped(RegExp(r'[A-Za-z]+'), (Match m) {
    final String word = m.group(0)!;
    final String lower = word.toLowerCase();
    if (knownEnglishWords.isEmpty || knownEnglishWords.contains(lower)) {
      return ' $word ';
    }
    return ' ${word.split('').join(' ')} ';
  });
  return s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

/// TTS Isolate 工作端入口（顶层函数）。
void _ttsIsolateEntry(SendPort mainSendPort) {
  final ReceivePort port = ReceivePort();
  mainSendPort.send(<dynamic>[_TtsCommand.ready, null, port.sendPort]);

  sherpa_onnx.OfflineTts? tts;
  int loadedSampleRate = 0;
  int loadedNumSpeakers = 0;
  final Set<String> knownEnglishWords = <String>{};

  // 串行化命令（严格 FIFO Future 链）：initialize 会 dispose 旧引擎，若此时
  // synthesize 仍在使用原生 Session，就会触发 use-after-free 直接闪退。
  Future<void> commandChain = Future<void>.value();
  port.listen((dynamic message) {
    commandChain = commandChain.then((_) async {
      if (message is! List || message.length < 4) return;
      final String cmd = message[0] as String;
      final dynamic payload = message[1];
      final SendPort reply = message[2] as SendPort;
      final String requestId = message[3] as String;

      try {
        switch (cmd) {
          case _TtsCommand.initialize:
            final KokoroModelConfig config =
                KokoroModelConfig.fromMap(payload as Map<String, dynamic>);
            tts?.free();
            tts = null;

            sherpa_onnx.initBindings();
            final bool hasPhontab =
                File(p.join(config.matchaDataDir, 'phontab')).existsSync();
            debugPrint(
              '[TTS] Matcha dataDir=${config.matchaDataDir}, phontabExists=$hasPhontab',
            );
            knownEnglishWords.clear();
            final File lexFile = File(config.matchaLexiconPath);
            if (lexFile.existsSync()) {
              for (final String line in lexFile.readAsLinesSync()) {
                if (line.isEmpty) continue;
                final int firstCode = line.codeUnitAt(0);
                if (firstCode >= 0x41 && firstCode <= 0x7A) {
                  final int sp = line.indexOf(' ');
                  if (sp > 0) {
                    knownEnglishWords.add(
                      line.substring(0, sp).toLowerCase(),
                    );
                  }
                }
              }
            }
            const String epLabel = 'CPU';
            final sherpa_onnx.OfflineTtsModelConfig modelConfig =
                sherpa_onnx.OfflineTtsModelConfig(
              matcha: sherpa_onnx.OfflineTtsMatchaModelConfig(
                acousticModel: config.matchaAcousticModelPath,
                vocoder: config.matchaVocoderPath,
                lexicon: config.matchaLexiconPath,
                tokens: config.matchaTokensPath,
                dataDir: config.matchaDataDir,
                dictDir: '',
              ),
              numThreads: config.numThreads,
              provider: 'cpu',
            );
            tts = sherpa_onnx.OfflineTts(
              sherpa_onnx.OfflineTtsConfig(
                model: modelConfig,
                // 中文日期/数字/电话正则化（绝对路径，逗号分隔；缺失为空串）
                ruleFsts: config.resolveRuleFsts(config.effectiveMatchaDir),
              ),
            );
            loadedSampleRate = tts!.sampleRate;
            loadedNumSpeakers = tts!.numSpeakers;
            reply.send(<dynamic>[
              _TtsCommand.initialize,
              <String, dynamic>{
                'sampleRate': loadedSampleRate,
                'numSpeakers': loadedNumSpeakers,
                'epLabel': epLabel,
              },
              requestId,
            ]);
            break;

          case _TtsCommand.synthesize:
            if (tts == null) {
              reply.send(<dynamic>[_TtsCommand.error, '引擎未初始化', requestId]);
              return;
            }
            final TtsRequest request =
                TtsRequest.fromMap(payload as Map<String, dynamic>);
            final int start = DateTime.now().millisecondsSinceEpoch;
            final String synthText =
                _prepareMatchaText(request.text, knownEnglishWords);
            final sherpa_onnx.GeneratedAudio audio = tts!.generate(
              text: synthText,
              sid: request.speakerId,
              speed: request.speed,
            );
            final Float32List samples = audio.samples;
            final int sr =
                audio.sampleRate > 0 ? audio.sampleRate : loadedSampleRate;
            final AudioDenoiseLevel denoiseLevel = request.denoiseLevel;
            // 在 Isolate 内直接完成去噪与 PCM16 WAV 编码，避免 Float32List 跨线程拷贝。
            final Uint8List wavBytes = (samples.isEmpty || sr <= 0)
                ? Uint8List(0)
                : WavUtil.encodePcm16Mono(
                    samples: samples,
                    sampleRate: sr,
                    denoiseLevel: denoiseLevel,
                    trimSilence: true,
                    trailingPauseMs: WavUtil.trailingPauseMsForText(
                      request.text,
                    ),
                  );
            reply.send(<dynamic>[
              _TtsCommand.synthesize,
              TtsResult(
                text: request.text,
                wavBytes: wavBytes,
                sampleRate: sr,
                durationMs: DateTime.now().millisecondsSinceEpoch - start,
              ).toMap(),
              requestId,
            ]);
            break;

          case _TtsCommand.dispose:
            tts?.free();
            tts = null;
            reply.send(<dynamic>[_TtsCommand.dispose, null, requestId]);
            port.close();
            break;

          default:
            reply.send(<dynamic>[_TtsCommand.error, '未知命令 $cmd', requestId]);
        }
      } catch (e) {
        reply.send(<dynamic>[_TtsCommand.error, e.toString(), requestId]);
      }
    });
  });
}

/// TTS 服务：管理独立 Isolate，加载模型、生成 WAV，含资源回收。
class TtsIsolateService {
  Isolate? _isolate;
  SendPort? _workerPort;
  ReceivePort? _mainPort;
  StreamSubscription<dynamic>? _subscription;

  final Map<String, Completer<dynamic>> _pending =
      <String, Completer<dynamic>>{};
  int _requestSeq = 0;

  /// 双优先级任务队列：前台播放/预合成永远插队在后台整章缓存之前执行。
  final Queue<_QueuedTtsTask<dynamic>> _highQueue =
      Queue<_QueuedTtsTask<dynamic>>();
  final Queue<_QueuedTtsTask<dynamic>> _lowQueue =
      Queue<_QueuedTtsTask<dynamic>>();
  bool _draining = false;

  /// 取消令牌：递增后，尚未开始执行的排队任务会被直接丢弃。
  int _cancelToken = 0;

  /// 已加载的模型目录与线程数（用于判断是否需要真正重载）。
  String? _loadedModelDir;
  String? _loadedMatchaDir;
  String _loadedEngineType = 'matcha';
  int _loadedNumThreads = 0;

  /// 主 Isolate 侧的生命周期串行锁，防止并发 initialize/dispose 互相覆盖或泄漏 Isolate。
  Future<void> _lifecycleChain = Future<void>.value();

  Future<T> _runLifecycle<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    _lifecycleChain = _lifecycleChain.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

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

  /// 每次本地合成完成时回调真实推理字数与耗时（不含队列排队等待）。
  void Function(int charCount, int durationMs)? onPerfSample;

  /// 丢弃所有尚未开始执行的排队合成请求。
  ///
  /// 正在执行的那一句无法中断（原生 FFI 不支持 cancel），但后续排队的
  /// 请求会被立刻丢弃，避免「切歌还在傻算旧句子」。
  void cancelPending() {
    _cancelToken++;
    while (_highQueue.isNotEmpty) {
      final _QueuedTtsTask<dynamic> task = _highQueue.removeFirst();
      if (!task.completer.isCompleted) {
        task.completer.completeError(const TtsCancelledException());
      }
    }
  }

  /// 把两条队列里尚未执行的请求全部以 [error] 收尾并清空。
  ///
  /// 直接 `clear()` 会让这些 Completer 永远挂着 —— 调用方（播放链路）就卡死
  /// 在 `await` 上。引擎重载与服务关闭都必须走这里收尾。
  void _failQueuedTasks(Object error) {
    for (final _QueuedTtsTask<dynamic> task in <_QueuedTtsTask<dynamic>>[
      ..._highQueue,
      ..._lowQueue
    ]) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(error);
      }
    }
    _highQueue.clear();
    _lowQueue.clear();
  }

  /// 启动 Isolate 并加载 Kokoro 模型。
  ///
  /// 若已用同一目录与线程数初始化过则直接复用；变化时会先卸载旧引擎再重载。
  Future<void> initialize(KokoroModelConfig config) =>
      _runLifecycle(() => _initializeInternal(config));

  Future<void> _initializeInternal(KokoroModelConfig config) async {
    if (_initialized &&
        _loadedEngineType == config.engineType &&
        _loadedModelDir == config.modelDir &&
        _loadedMatchaDir == config.matchaDir &&
        _loadedNumThreads == config.numThreads) {
      return;
    }

    if (_initialized) {
      debugPrint('[TTS] 模型配置变更，卸载旧引擎后再重载');
      await _disposeInternal();
    }

    final List<String> missing = config.missingFiles();
    if (missing.isNotEmpty) {
      debugPrint('[TTS] 模型文件缺失: ${missing.join(", ")}');
      throw MissingModelFilesException(missing);
    }

    final String activeDir = config.effectiveMatchaDir;
    final Directory data = Directory(config.matchaDataDir);
    final List<String> modelFiles = <String>[
      config.matchaAcousticModelPath,
      config.matchaVocoderPath,
      config.matchaLexiconPath,
      config.matchaTokensPath,
      ...config
          .resolveRuleFsts(activeDir)
          .split(',')
          .where((path) => path.isNotEmpty),
      if (await data.exists())
        ...await data
            .list(recursive: true)
            .where((entry) => entry is File)
            .map((entry) => entry.path)
            .toList(),
    ]..sort();
    final String modelIdentity =
        (await Future.wait(modelFiles.map((path) async {
      final FileStat stat = await File(path).stat();
      return '$path:${stat.size}:${stat.modified.microsecondsSinceEpoch}';
    })))
            .join('\n');
    _failQueuedTasks(StateError('[TTS] 引擎重载，排队任务已作废'));
    _draining = false;

    debugPrint(
      '[TTS] 启动推理 Isolate (${config.engineType}), 模型目录: $activeDir',
    );
    _mainPort = ReceivePort();
    final Completer<SendPort> ready = Completer<SendPort>();
    _subscription = _mainPort!.listen(
      (dynamic message) => _onMessage(message, ready),
    );

    _isolate = await Isolate.spawn(_ttsIsolateEntry, _mainPort!.sendPort);
    _workerPort = await ready.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw TimeoutException('TTS Isolate 启动超时'),
    );

    final Map<String, dynamic> info = await _send<Map<String, dynamic>>(
      _TtsCommand.initialize,
      config.toMap(),
    );
    _sampleRate = info['sampleRate'] as int? ?? 0;
    _numSpeakers = info['numSpeakers'] as int? ?? 0;
    final List<dynamic>? rawNames = info['speakerNames'] as List<dynamic>?;
    _speakerNames = rawNames != null
        ? List<String>.unmodifiable(rawNames.map((dynamic e) => e.toString()))
        : const <String>[];
    _epLabel = info['epLabel'] as String? ?? '';
    _loadedEngineType = config.engineType;
    _loadedModelDir = config.modelDir;
    _loadedMatchaDir = config.matchaDir;
    _loadedNumThreads = config.numThreads;
    _modelCacheIdentity = modelIdentity;
    _initialized = true;
    debugPrint(
      '[TTS] 初始化完成 (${config.engineType}): $_numSpeakers 个音色, $_sampleRate Hz, threads=${config.numThreads}',
    );
  }

  /// 合成一句（串行执行，可被 [cancelPending] 抢占）。
  Future<TtsResult> synthesize(
    TtsRequest request, {
    bool highPriority = true,
  }) async {
    if (!_initialized || _workerPort == null) {
      throw StateError('[TTS] 服务未初始化，请先调用 initialize()');
    }
    final Map<String, dynamic> map =
        await _sendSerialized<Map<String, dynamic>>(
      _TtsCommand.synthesize,
      request.toMap(),
      highPriority: highPriority,
    );
    final TtsResult result = TtsResult.fromMap(map);
    final int chars = request.text.runes.length;
    if (chars > 0 && result.durationMs > 0) {
      onPerfSample?.call(chars, result.durationMs);
    }
    debugPrint(
      '[TTS] 合成完成: ${request.text.length}字 / ${result.durationMs}ms',
    );
    return result;
  }

  /// 计算某句对应的 WAV 缓存路径（确定性命名，便于磁盘命中检查）。
  ///
  /// 命名规则统一由 [WavCacheNaming] 提供，禁止在此另写一份字符串拼接 ——
  /// 统计端 `WavCacheCoordinator.countDiskCachedSentences` 用的是同一个函数，
  /// 两处一旦分叉，「已缓存 N/M」就会永远算错。
  String _modelCacheIdentity = '';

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
        variant: <String>[denoise.name, _modelCacheIdentity],
        extension: 'wav',
      );

  Future<String> wavPathFor({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
  }) async {
    final AudioCacheProfile profile = cacheProfile(
      speakerId: request.speakerId,
      speed: request.speed,
      denoise: request.denoiseLevel,
      engineType: request.engineType,
    );
    final Directory dir = await WavCacheNaming.directory();
    return p.join(
        dir.path,
        WavCacheNaming.fileNameOf(
          bookId: bookId,
          chapterIndex: chapterIndex,
          sentenceIndex: sentenceIndex,
          text: request.text,
          profile: profile,
        ));
  }

  /// 合成并写入 WAV 缓存（返回绝对路径）。
  ///
  /// [highPriority] 为 true 时插队在后台缓存任务之前，保证当前播放不断流。
  Future<String> synthesizeToWav({
    required TtsRequest request,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    bool highPriority = true,
  }) async {
    final String modelIdentity = _modelCacheIdentity;
    final String path = await wavPathFor(
      request: request,
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
    );
    final File file = File(path);
    if (await WavCacheNaming.findAudio(path) != null) {
      debugPrint('[TTS] 命中磁盘 WAV 缓存: $path');
      return path;
    }

    if (!_initialized || modelIdentity != _modelCacheIdentity) {
      throw TtsCancelledException();
    }
    final TtsResult result =
        await synthesize(request, highPriority: highPriority);
    if (!_initialized || modelIdentity != _modelCacheIdentity) {
      throw TtsCancelledException();
    }
    if (result.isEmpty || result.sampleRate <= 0) {
      debugPrint('[TTS] 空音频，跳过: 字节=${result.wavBytes.length} '
          '采样率=${result.sampleRate} 文本=${request.text}');
      throw TtsEmptyAudioException(request.text);
    }

    if (_sampleRate > 0 && result.sampleRate != _sampleRate) {
      debugPrint(
        '[TTS] 采样率不一致: 结果=${result.sampleRate}Hz 引擎=${_sampleRate}Hz，'
        '按结果采样率写 WAV 头',
      );
    }

    // WAV 已在 Isolate 内编码完成，主线程直接落盘，省掉一次大数组拷贝。
    await WavCacheNaming.writeAudio(file, result.wavBytes);
    debugPrint('[TTS] WAV 已写入: $path');
    return path;
  }

  /// 统计当前 WAV 缓存文件数与总字节数。
  static Future<({int count, int bytes})> getCacheStats({
    Directory? directory,
  }) async {
    final Directory wavDir = directory ?? await WavCacheNaming.directory();
    int count = 0;
    int bytes = 0;
    await for (final FileSystemEntity entity in wavDir.list()) {
      if (entity is File && WavCacheNaming.isAudioFile(entity.path)) {
        try {
          bytes += await entity.length();
          count++;
        } on FileSystemException {
          // 忽略并发删除
        }
      }
    }
    return (count: count, bytes: bytes);
  }

  /// App 启动时清理过期 WAV 缓存（保留 7 天内已缓存文件以支持跨启动复用）。
  static Future<int> cleanStaleCache({
    Duration maxAge = const Duration(days: 7),
    Directory? directory,
  }) async {
    final Directory wavDir = directory ?? await WavCacheNaming.directory();
    final DateTime cutoff = DateTime.now().subtract(maxAge);
    int count = 0;
    await for (final FileSystemEntity entity in wavDir.list()) {
      if (entity is File && WavCacheNaming.isAudioFile(entity.path)) {
        try {
          final FileStat stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
            count++;
          }
        } on FileSystemException {
          // 忽略并发删除或占用
        }
      }
    }
    debugPrint('[TTS] 启动清理过期缓存: $count 个文件');
    return count;
  }

  /// 清理已播放过的旧 WAV（句索引小于 beforeIndex）。
  ///
  /// [protectedChapters] 内的章节整章跳过（用户主动「缓存整章」的内容）。
  static Future<int> cleanupBefore({
    required String bookId,
    required int chapterIndex,
    required int beforeIndex,
    Set<int> protectedChapters = const <int>{},
    Directory? directory,
    bool Function()? isStillValid,
  }) async {
    final Directory wavDir = directory ?? await WavCacheNaming.directory();
    final RegExp pattern = WavCacheNaming.bookPattern(bookId);
    int removed = 0;

    await for (final FileSystemEntity entity in wavDir.list()) {
      if (isStillValid?.call() == false) break;
      if (entity is! File) continue;
      final RegExpMatch? match = pattern.firstMatch(p.basename(entity.path));
      if (match == null) continue;
      final int chapter = int.tryParse(match.group(1) ?? '') ?? -1;
      final int sentence = int.tryParse(match.group(2) ?? '') ?? -1;
      if (protectedChapters.contains(chapter)) continue;
      if (chapter < chapterIndex ||
          (chapter == chapterIndex && sentence < beforeIndex)) {
        try {
          await entity.delete();
          removed++;
        } on FileSystemException {
          debugPrint('[TTS] 文件占用，跳过清理: ${entity.path}');
        }
      }
    }
    return removed;
  }

  /// 销毁 Isolate 与原生指针，防止内存泄漏。
  Future<void> dispose() => _runLifecycle(_disposeInternal);

  Future<void> _disposeInternal() async {
    // 先丢弃排队任务，避免 dispose 命令排在大量合成请求之后。
    cancelPending();

    if (_workerPort != null && _initialized) {
      try {
        await _send<dynamic>(_TtsCommand.dispose, null).timeout(
          const Duration(seconds: 5),
        );
      } catch (e) {
        debugPrint('[TTS] dispose 命令超时: $e');
      }
    }
    await _subscription?.cancel();
    _mainPort?.close();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _workerPort = null;
    _subscription = null;
    _mainPort = null;
    _initialized = false;
    _loadedModelDir = null;
    _loadedMatchaDir = null;
    _loadedEngineType = 'matcha';
    _loadedNumThreads = 0;
    _speakerNames = const <String>[];
    _epLabel = '';

    _failQueuedTasks(StateError('[TTS] 服务已关闭'));

    for (final Completer<dynamic> completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('[TTS] 服务已关闭'));
      }
    }
    _pending.clear();
    debugPrint('[TTS] Isolate 已销毁，原生指针已释放');
  }

  Future<T> _sendSerialized<T>(
    String command,
    dynamic payload, {
    bool highPriority = true,
  }) {
    final Completer<T> completer = Completer<T>();
    final _QueuedTtsTask<T> task = _QueuedTtsTask<T>(
      command: command,
      payload: payload,
      token: _cancelToken,
      completer: completer,
      isHighPriority: highPriority,
    );
    if (highPriority) {
      _highQueue.addLast(task);
    } else {
      _lowQueue.addLast(task);
    }
    if (!_draining) unawaited(_drainQueues());
    return completer.future;
  }

  Future<void> _drainQueues() async {
    _draining = true;
    try {
      while (_highQueue.isNotEmpty || _lowQueue.isNotEmpty) {
        final _QueuedTtsTask<dynamic> task = _highQueue.isNotEmpty
            ? _highQueue.removeFirst()
            : _lowQueue.removeFirst();

        // 高优先级任务若已被后续抢占取消则跳过；低优先级任务不随前台跳转取消。
        if (task.isHighPriority && task.token != _cancelToken) {
          if (!task.completer.isCompleted) {
            task.completer.completeError(const TtsCancelledException());
          }
          continue;
        }
        try {
          final dynamic value =
              await _send<dynamic>(task.command, task.payload);
          if (!task.completer.isCompleted) task.completer.complete(value);
        } catch (error) {
          if (!task.completer.isCompleted) task.completer.completeError(error);
        }
      }
    } finally {
      _draining = false;
    }
  }

  Future<T> _send<T>(String command, dynamic payload) {
    final SendPort? worker = _workerPort;
    final ReceivePort? main = _mainPort;
    if (worker == null || main == null) {
      return Future<T>.error(StateError('[TTS] 服务已关闭'));
    }

    final String requestId = 'req_${++_requestSeq}';
    final Completer<dynamic> completer = Completer<dynamic>();
    _pending[requestId] = completer;
    worker.send(<dynamic>[command, payload, main.sendPort, requestId]);
    return completer.future.then((dynamic value) => value as T).whenComplete(
          () => _pending.remove(requestId),
        );
  }

  void _onMessage(dynamic message, Completer<SendPort> ready) {
    if (message is! List || message.isEmpty) return;
    final String type = message[0] as String;

    if (type == _TtsCommand.ready) {
      if (!ready.isCompleted) ready.complete(message[2] as SendPort);
      return;
    }
    if (message.length < 3) return;

    final String requestId = message[2] as String;
    final Completer<dynamic>? completer = _pending[requestId];
    if (completer == null) return;

    if (type == _TtsCommand.error) {
      completer.completeError(Exception(message[1] as String? ?? 'TTS 错误'));
    } else {
      completer.complete(message[1]);
    }
  }
}

class _QueuedTtsTask<T> {
  const _QueuedTtsTask({
    required this.command,
    required this.payload,
    required this.token,
    required this.completer,
    required this.isHighPriority,
  });

  final String command;
  final dynamic payload;
  final int token;
  final Completer<T> completer;
  final bool isHighPriority;
}
