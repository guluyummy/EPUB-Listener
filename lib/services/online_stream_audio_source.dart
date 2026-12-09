// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// 在线 TTS 的流式音频源。
///
/// 服务端边合成边返回 MP3 分块，播放器可以在整段合成完成前开始播放。
///
/// 关键点：just_audio 在 iOS/macOS 上通过本地代理提供音频，代理**一定会**
/// 把播放器的 `Range` 请求透传给 [request]（见 just_audio 内部
/// `_proxyHandlerForSource`）。早期实现遇到 Range 直接抛异常，会导致代理返回
/// 500、播放器立刻失败，进而静默回退到"等整段合成完再播"的老路径。
///
/// 因此这里不做字节定位：已收到的分块缓存在内存里，任何请求都返回一个
/// 从字节 0 开始、随下载增长的同一条流（HTTP 200 + chunked）。这符合
/// "200 表示返回完整资源"的语义，也允许播放器多次请求同一资源。
class OnlineStreamAudioSource extends StreamAudioSource {
  OnlineStreamAudioSource({required this.openStream});

  /// 打开服务端流式响应，返回逐块产出的 MP3 字节流。
  final Future<Stream<List<int>>> Function() openStream;

  final List<Uint8List> _chunks = <Uint8List>[];
  final List<Completer<void>> _waiters = <Completer<void>>[];
  int _totalBytes = 0;
  bool _finished = false;
  Object? _error;
  StackTrace? _stackTrace;
  Future<void>? _downloadTask;

  /// 已收到的字节数，用于诊断日志。
  int get receivedBytes => _totalBytes;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    // 刻意忽略 Range：本流无法定位到任意字节，且 200 必须返回完整资源。
    unawaited(_ensureDownload());
    return StreamAudioResponse(
      rangeRequestsSupported: false,
      sourceLength: null,
      contentLength: null,
      offset: null,
      contentType: 'audio/mpeg',
      stream: _readFromStart(),
    );
  }

  Future<void> _ensureDownload() => _downloadTask ??= _download();

  Future<void> _download() async {
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final Stream<List<int>> stream = await openStream();
      await for (final List<int> chunk in stream) {
        if (chunk.isEmpty) continue;
        _chunks.add(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
        _totalBytes += chunk.length;
        _wakeAll();
      }
      debugPrint(
        '[Stream] 流式音频下载完成 | 字节=$_totalBytes | '
        '耗时=${stopwatch.elapsedMilliseconds}ms',
      );
    } catch (error, stackTrace) {
      _error = error;
      _stackTrace = stackTrace;
      debugPrint(
        '[Stream] 流式音频中断 | 已收=$_totalBytes 字节 | 错误=$error',
      );
    } finally {
      _finished = true;
      _wakeAll();
    }
  }

  Stream<List<int>> _readFromStart() async* {
    int index = 0;
    while (true) {
      if (index < _chunks.length) {
        yield _chunks[index];
        index++;
        continue;
      }
      if (_finished) {
        // 一个字节都没收到才算失败，让上层回退到落盘合成；
        // 收到过数据就正常结束，避免把已能播放的句子判为失败。
        if (_totalBytes == 0 && _error != null) {
          Error.throwWithStackTrace(
            _error!,
            _stackTrace ?? StackTrace.current,
          );
        }
        return;
      }
      await _waitForMore();
    }
  }

  Future<void> _waitForMore() {
    final Completer<void> completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void _wakeAll() {
    if (_waiters.isEmpty) return;
    final List<Completer<void>> pending = List<Completer<void>>.of(_waiters);
    _waiters.clear();
    for (final Completer<void> completer in pending) {
      if (!completer.isCompleted) completer.complete();
    }
  }
}
