import 'dart:async';

import 'package:flutter/foundation.dart';

/// 睡眠定时状态：未开启、倒计时（剩余秒数）、或播完本章停止。
class SleepTimerState {
  const SleepTimerState({
    this.remainingSeconds = 0,
    this.afterChapter = false,
  });

  final int remainingSeconds;
  final bool afterChapter;

  bool get isActive => remainingSeconds > 0 || afterChapter;
}

/// 睡眠定时控制器：负责倒计时停播与「播完本章停止」状态管理。
class SleepTimerController {
  SleepTimerController({required Future<void> Function() onTimeout})
      : _onTimeout = onTimeout;

  final Future<void> Function() _onTimeout;
  final ValueNotifier<SleepTimerState> notifier =
      ValueNotifier<SleepTimerState>(const SleepTimerState());

  Timer? _timer;

  SleepTimerState get state => notifier.value;

  /// 设置定时（分钟）；[minutes] <= 0 时关闭定时。
  void setMinutes(int minutes) {
    _timer?.cancel();
    _timer = null;
    if (minutes <= 0) {
      notifier.value = const SleepTimerState();
      return;
    }
    int left = minutes * 60;
    notifier.value = SleepTimerState(remainingSeconds: left);
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      left--;
      if (left <= 0) {
        timer.cancel();
        _timer = null;
        notifier.value = const SleepTimerState();
        debugPrint('[SleepTimer] 定时到点，自动暂停');
        unawaited(_onTimeout());
      } else {
        notifier.value = SleepTimerState(remainingSeconds: left);
      }
    });
  }

  /// 设置「播完本章后停止」。
  void setAfterChapter() {
    _timer?.cancel();
    _timer = null;
    notifier.value = const SleepTimerState(afterChapter: true);
    debugPrint('[SleepTimer] 已设置：播完本章停止');
  }

  /// 取消当前睡眠定时。
  void cancel() {
    _timer?.cancel();
    _timer = null;
    if (notifier.value.isActive) {
      notifier.value = const SleepTimerState();
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    notifier.dispose();
  }
}
