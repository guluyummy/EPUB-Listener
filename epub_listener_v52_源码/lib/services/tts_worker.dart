import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../models/kokoro_model_config.dart';
import '../utils/wav_util.dart';
import 'tts_types.dart';

/// Isolate 命令常量。
class TtsWorkerCommand {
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
  mainSendPort.send(<dynamic>[TtsWorkerCommand.ready, null, port.sendPort]);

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
          case TtsWorkerCommand.initialize:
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
              TtsWorkerCommand.initialize,
              <String, dynamic>{
                'sampleRate': loadedSampleRate,
                'numSpeakers': loadedNumSpeakers,
                'epLabel': epLabel,
              },
              requestId,
            ]);
            break;

          case TtsWorkerCommand.synthesize:
            if (tts == null) {
              reply
                  .send(<dynamic>[TtsWorkerCommand.error, '引擎未初始化', requestId]);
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
              TtsWorkerCommand.synthesize,
              TtsResult(
                text: request.text,
                wavBytes: wavBytes,
                sampleRate: sr,
                durationMs: DateTime.now().millisecondsSinceEpoch - start,
              ).toMap(),
              requestId,
            ]);
            break;

          case TtsWorkerCommand.dispose:
            tts?.free();
            tts = null;
            reply.send(<dynamic>[TtsWorkerCommand.dispose, null, requestId]);
            port.close();
            break;

          default:
            reply.send(
                <dynamic>[TtsWorkerCommand.error, '未知命令 $cmd', requestId]);
        }
      } catch (e) {
        if (cmd == TtsWorkerCommand.initialize) {
          tts?.free();
          tts = null;
        }
        reply.send(<dynamic>[TtsWorkerCommand.error, e.toString(), requestId]);
      }
    });
  });
}

/// 单个 isolate 的通信与资源所有权，实例关闭后不可复用。
class TtsWorker {
  Isolate? _isolate;
  SendPort? _workerPort;
  final ReceivePort _mainPort = ReceivePort();
  final ReceivePort _exitPort = ReceivePort();
  final ReceivePort _errorPort = ReceivePort();
  final Completer<SendPort> _ready = Completer<SendPort>();
  final Map<int, Completer<dynamic>> _pending = <int, Completer<dynamic>>{};
  int _sequence = 0;
  bool _closed = false;

  TtsWorker() {
    _mainPort.listen(_onMessage);
    _exitPort.listen((_) => close(StateError('[TTS] worker 已退出')));
    _errorPort.listen((dynamic error) => close(StateError('[TTS] $error')));
  }

  Future<Map<String, dynamic>> initialize(KokoroModelConfig config) async {
    try {
      final Isolate isolate = await Isolate.spawn(
        _ttsIsolateEntry,
        _mainPort.sendPort,
        onExit: _exitPort.sendPort,
        onError: _errorPort.sendPort,
      );
      if (_closed) {
        isolate.kill(priority: Isolate.immediate);
        throw StateError('[TTS] worker 已关闭');
      }
      _isolate = isolate;
      _workerPort = await _ready.future.timeout(const Duration(seconds: 15));
      return await send<Map<String, dynamic>>(
        TtsWorkerCommand.initialize,
        config.toMap(),
      );
    } catch (error) {
      close(error);
      rethrow;
    }
  }

  Future<T> send<T>(String command, dynamic payload) {
    if (_closed || _workerPort == null) {
      return Future<T>.error(StateError('[TTS] worker 已关闭'));
    }
    final int id = ++_sequence;
    final Completer<dynamic> completer = Completer<dynamic>();
    _pending[id] = completer;
    _workerPort!.send(<dynamic>[
      command,
      payload,
      _mainPort.sendPort,
      id.toString(),
    ]);
    return completer.future.then((dynamic value) => value as T).whenComplete(
          () => _pending.remove(id),
        );
  }

  void _onMessage(dynamic message) {
    if (_closed || message is! List || message.length < 3) return;
    if (message[0] == TtsWorkerCommand.ready) {
      if (!_ready.isCompleted) _ready.complete(message[2] as SendPort);
      return;
    }
    final Completer<dynamic>? completer =
        _pending[int.tryParse(message[2].toString())];
    if (completer == null || completer.isCompleted) return;
    if (message[0] == TtsWorkerCommand.error) {
      completer.completeError(Exception(message[1].toString()));
    } else {
      completer.complete(message[1]);
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    try {
      if (_workerPort != null) {
        await send<dynamic>(TtsWorkerCommand.dispose, null)
            .timeout(const Duration(seconds: 5));
      }
    } catch (error) {
      debugPrint('[TTS] worker 释放: $error');
    } finally {
      close(StateError('[TTS] worker 已关闭'));
    }
  }

  void close(Object error) {
    if (_closed) return;
    _closed = true;
    // ready 尚未被 await 时也安装错误处理，避免 spawn 失败产生未处理错误。
    if (!_ready.isCompleted) {
      unawaited(_ready.future.then<void>((_) {}, onError: (Object _) {}));
      _ready.completeError(error);
    }
    for (final Completer<dynamic> completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
    _mainPort.close();
    _exitPort.close();
    _errorPort.close();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _workerPort = null;
  }
}
