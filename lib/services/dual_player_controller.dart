import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

/// 双 AudioPlayer Ping-Pong 预加载与无缝切句控制器。
///
/// 维护主/备两个 [AudioPlayer] 槽位（若外部测试仅注入单个播放器则退化为单槽位），
/// 负责事件流绑定、下一句预加载、槽位瞬时切换及资源释放。
class DualPlayerController {
  DualPlayerController({
    AudioPlayer? player,
    AudioPlayer? standbyPlayer,
    required this.onActivePlayerState,
    required this.onActiveDuration,
  })  : _playerA = player ?? AudioPlayer(),
        _standbyPlayer =
            standbyPlayer ?? (player == null ? AudioPlayer() : null),
        _keepAlivePlayer = player == null ? AudioPlayer() : null;

  final AudioPlayer _playerA;
  final AudioPlayer? _standbyPlayer;
  final AudioPlayer? _keepAlivePlayer;
  bool _keepAliveReady = false;
  bool _keepAlivePlaying = false;
  final void Function(PlayerState state) onActivePlayerState;
  final void Function(Duration? duration) onActiveDuration;

  int _activeSlot = 0;
  int _preloadGeneration = 0;
  int? _preloadedChapter;
  int? _preloadedIndex;
  String? _preloadedPath;
  Future<void>? _preloadTask;

  StreamSubscription<PlayerState>? _playerStateSubA;
  StreamSubscription<PlayerState>? _playerStateSubB;
  StreamSubscription<Duration?>? _durationSubA;
  StreamSubscription<Duration?>? _durationSubB;

  AudioPlayer get _activePlayer =>
      (_activeSlot == 0 || _standbyPlayer == null) ? _playerA : _standbyPlayer;

  AudioPlayer? get _inactivePlayer => _standbyPlayer == null
      ? null
      : (_activeSlot == 0 ? _standbyPlayer : _playerA);

  /// 绑定双播放器状态流与时长流。
  void bind() {
    _playerStateSubA = _playerA.playerStateStream.listen((PlayerState state) {
      if (_activeSlot == 0) onActivePlayerState(state);
    });
    _durationSubA = _playerA.durationStream.listen((Duration? d) {
      if (_activeSlot == 0) onActiveDuration(d);
    });
    final AudioPlayer? standby = _standbyPlayer;
    if (standby != null) {
      _playerStateSubB = standby.playerStateStream.listen((PlayerState state) {
        if (_activeSlot == 1) onActivePlayerState(state);
      });
      _durationSubB = standby.durationStream.listen((Duration? d) {
        if (_activeSlot == 1) onActiveDuration(d);
      });
    }
    debugPrint('[Audio] AudioPlayer 双播放器事件绑定完成');
  }

  /// 触发当前激活槽位播放（不阻塞等待整句播完）。
  void play() {
    unawaited(_activePlayer.play().catchError((Object e) {
      debugPrint('[Audio] 播放异常: $e');
    }));
  }

  Future<void> pause() => _activePlayer.pause();

  Future<void> stop() => _activePlayer.stop();

  Future<void> seek(Duration position) => _activePlayer.seek(position);

  /// 当前激活播放器的播放位置与音频总时长。
  /// 用于在收到 completed 时校验「是否真的播到末尾」，防止提前判定导致尾句被吞。
  Duration get activePosition => _activePlayer.position;
  Duration? get activeDuration => _activePlayer.duration;

  /// 同步激活槽位（以及已预加载的备用槽位）的倍速。
  Future<void> setSpeed(double speed) async {
    await _activePlayer.setSpeed(speed);
    final AudioPlayer? standby = _inactivePlayer;
    if (standby != null && _preloadedPath != null) {
      // 预加载槽位设速失败不影响当前播放，但要留痕，否则真机排查时毫无线索。
      unawaited(standby.setSpeed(speed).catchError((Object e) {
        debugPrint('[Audio] 预加载槽位设速失败（忽略）: $e');
      }));
    }
  }

  /// 若当前激活槽位倍速偏离目标值，则重新应用（兼容切源后重置倍速的平台）。
  Future<void> syncSpeedIfNeeded(double speed) async {
    if ((speed - 1.0).abs() > 0.01) {
      await _activePlayer.setSpeed(speed);
    }
  }

  /// 在当前激活槽位加载本地 WAV 文件（切源前重置非 idle 状态，防卡死）。
  Future<void> setFilePath(String path) async {
    if (_activePlayer.processingState != ProcessingState.idle) {
      await _activePlayer.stop();
    }
    await _activePlayer.setFilePath(path);
  }

  /// 在当前激活槽位加载流式音频源（收到首个分块后即可开始播放）。
  Future<void> setAudioSource(AudioSource source) async {
    if (_activePlayer.processingState != ProcessingState.idle) {
      await _activePlayer.stop();
    }
    await _activePlayer.setAudioSource(source);
  }

  /// 尝试通过 Ping-Pong 切换到已预加载好的备用槽位，成功返回 `true`。
  Future<bool> trySwitchToPreloaded({
    required int chapterIndex,
    required int sentenceIndex,
    required bool Function() isEpochValid,
  }) async {
    final bool canPingPong = _standbyPlayer != null &&
        _preloadedChapter == chapterIndex &&
        _preloadedIndex == sentenceIndex &&
        (_preloadedPath != null || _preloadTask != null);
    if (!canPingPong) return false;

    if (_preloadTask != null) {
      await _preloadTask;
    }
    if (!isEpochValid()) return false;
    if (_preloadedChapter != chapterIndex ||
        _preloadedIndex != sentenceIndex ||
        _preloadedPath == null) {
      return false;
    }

    final AudioPlayer prevPlayer = _activePlayer;
    _activeSlot = 1 - _activeSlot;
    clearPreload();
    if (prevPlayer.processingState != ProcessingState.idle) {
      unawaited(prevPlayer.stop().catchError((Object e) {
        debugPrint('[Audio] 回收旧播放槽位失败（忽略）: $e');
      }));
    }
    return true;
  }

  /// 清空当前预加载记录（抢占或未命中时调用）。
  void clearPreload() {
    _preloadGeneration++;
    _preloadedChapter = null;
    _preloadedIndex = null;
    _preloadedPath = null;
    _preloadTask = null;
  }

  /// 在备用槽位提前合成并挂载下一句 WAV。
  Future<void> preloadNext({
    required int chapterIndex,
    required int nextIndex,
    required double speed,
    required bool Function() isEpochValid,
    required Future<String> Function() synthesizePath,
  }) async {
    final AudioPlayer? standby = _inactivePlayer;
    if (standby == null || !isEpochValid()) return;

    final int gen = ++_preloadGeneration;
    _preloadedChapter = chapterIndex;
    _preloadedIndex = nextIndex;
    _preloadedPath = null;

    bool isStillCurrent() =>
        isEpochValid() &&
        gen == _preloadGeneration &&
        identical(standby, _inactivePlayer);

    final Future<void> task = () async {
      try {
        final String nextPath = await synthesizePath();
        if (!isStillCurrent() || !await File(nextPath).exists()) return;
        if (standby.processingState != ProcessingState.idle) {
          await standby.stop();
        }
        if (!isStillCurrent()) return;
        await standby.setFilePath(nextPath);
        if (!isStillCurrent()) return;
        if ((speed - 1.0).abs() > 0.01) {
          await standby.setSpeed(speed);
        }
        if (isStillCurrent() &&
            _preloadedChapter == chapterIndex &&
            _preloadedIndex == nextIndex) {
          _preloadedPath = nextPath;
        }
      } catch (e) {
        if (gen == _preloadGeneration &&
            _preloadedChapter == chapterIndex &&
            _preloadedIndex == nextIndex) {
          _preloadedPath = null;
        }
        debugPrint('[Audio] Ping-Pong 预加载句#$nextIndex 跳过: $e');
      }
    }();
    _preloadTask = task;
    await task;
  }

  static const MethodChannel _iosSessionChannel =
      MethodChannel('com.epub_listener/audio_session');

  bool get isCurrentIdleOrCompleted =>
      _activePlayer.processingState == ProcessingState.idle ||
      _activePlayer.processingState == ProcessingState.completed;

  /// 后台静音保活：iOS 走原生 AVAudioPlayer (numberOfLoops=-1, volume=0.01)，其余平台用轻量静音流。
  Future<void> startKeepAlive() async {
    if (_keepAlivePlaying) return;
    _keepAlivePlaying = true;
    if (!kIsWeb && Platform.isIOS) {
      try {
        await _iosSessionChannel.invokeMethod<void>('startKeepAlive');
        debugPrint('[KeepAlive] 已启动 iOS 原生 AVAudioPlayer 静音保活');
      } catch (e) {
        _keepAlivePlaying = false;
        debugPrint('[KeepAlive] 启动 iOS 原生保活失败: $e');
      }
      return;
    }

    final AudioPlayer? ka = _keepAlivePlayer;
    if (ka == null) return;
    try {
      if (!_keepAliveReady) {
        final String silentPath = await _ensureSilentWav();
        await ka.setVolume(0.01);
        await ka.setLoopMode(LoopMode.one);
        await ka.setFilePath(silentPath);
        _keepAliveReady = true;
      }
      unawaited(ka.play().catchError((Object e) {
        debugPrint('[KeepAlive] 保活静音播放异常（忽略）: $e');
      }));
      debugPrint('[KeepAlive] 已启动静音保活');
    } catch (e) {
      _keepAlivePlaying = false;
      debugPrint('[KeepAlive] 启动静音保活失败（忽略）: $e');
    }
  }

  /// 停止后台静音保活（暂停、停止或全书播完时调用）。
  Future<void> stopKeepAlive() async {
    if (!_keepAlivePlaying) return;
    _keepAlivePlaying = false;
    if (!kIsWeb && Platform.isIOS) {
      try {
        await _iosSessionChannel.invokeMethod<void>('stopKeepAlive');
        debugPrint('[KeepAlive] 已停止 iOS 原生 AVAudioPlayer 静音保活');
      } catch (_) {}
      return;
    }
    final AudioPlayer? ka = _keepAlivePlayer;
    if (ka == null) return;
    try {
      await ka.pause();
      debugPrint('[KeepAlive] 已停止静音保活');
    } catch (_) {}
  }

  static Future<String> _ensureSilentWav() async {
    final File file =
        File('${Directory.systemTemp.path}/epub_listener_keepalive.wav');
    if (await file.exists() && await file.length() >= 44 + 16000) {
      return file.path;
    }
    const int sampleRate = 16000;
    const int dataBytes = 16000; // 0.5 秒 16kHz 16-bit mono 静音
    final ByteData header = ByteData(44);
    void writeAscii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        header.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    header.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    header.setUint32(40, dataBytes, Endian.little);

    final Uint8List wav = Uint8List(44 + dataBytes);
    wav.setRange(0, 44, header.buffer.asUint8List());
    await file.writeAsBytes(wav, flush: true);
    return file.path;
  }

  /// 取消所有流订阅并释放双播放器资源。
  Future<void> dispose() async {
    clearPreload();
    await stopKeepAlive();
    await _playerStateSubA?.cancel();
    await _playerStateSubB?.cancel();
    await _durationSubA?.cancel();
    await _durationSubB?.cancel();
    _playerStateSubA = null;
    _playerStateSubB = null;
    _durationSubA = null;
    _durationSubB = null;

    await _playerA.dispose();
    await _standbyPlayer?.dispose();
    await _keepAlivePlayer?.dispose();
  }
}
