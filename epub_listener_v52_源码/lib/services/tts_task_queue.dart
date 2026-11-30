import 'dart:async';
import 'dart:collection';

import 'tts_types.dart';

/// 单代引擎的串行双优先级队列。关闭后不再接受任务。
class TtsTaskQueue {
  final Queue<_TtsTask<dynamic>> _high = Queue<_TtsTask<dynamic>>();
  final Queue<_TtsTask<dynamic>> _low = Queue<_TtsTask<dynamic>>();
  _TtsTask<dynamic>? _active;
  bool _draining = false;
  Object? _closedError;

  Future<T> add<T>(Future<T> Function() action, {bool highPriority = true}) {
    final Object? error = _closedError;
    if (error != null) return Future<T>.error(error);
    final _TtsTask<T> task = _TtsTask<T>(action);
    (highPriority ? _high : _low).add(task);
    if (!_draining) unawaited(_drain());
    return task.completer.future;
  }

  /// 仅取消尚未开始的前台任务，后台缓存与运行中的任务继续。
  void cancelPending() {
    _fail(_high, const TtsCancelledException());
  }

  /// 运行中的底层操作可继续收尾，但其结果不会再交给调用方。
  void close(Object error) {
    if (_closedError != null) return;
    _closedError = error;
    _active?.fail(error);
    _fail(_high, error);
    _fail(_low, error);
  }

  void _fail(Queue<_TtsTask<dynamic>> queue, Object error) {
    while (queue.isNotEmpty) {
      queue.removeFirst().fail(error);
    }
  }

  Future<void> _drain() async {
    _draining = true;
    try {
      while (_closedError == null && (_high.isNotEmpty || _low.isNotEmpty)) {
        final _TtsTask<dynamic> task =
            (_high.isNotEmpty ? _high : _low).removeFirst();
        _active = task;
        try {
          final dynamic result = await task.action();
          if (!task.completer.isCompleted) task.completer.complete(result);
        } catch (error, stack) {
          if (!task.completer.isCompleted) {
            task.completer.completeError(error, stack);
          }
        } finally {
          _active = null;
        }
      }
    } finally {
      _draining = false;
    }
  }
}

class _TtsTask<T> {
  _TtsTask(this.action);

  final Future<T> Function() action;
  final Completer<T> completer = Completer<T>();

  void fail(Object error) {
    if (!completer.isCompleted) completer.completeError(error);
  }
}
