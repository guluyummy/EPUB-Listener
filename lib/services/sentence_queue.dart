/// `SentenceQueue` 状态流转返回的指令。
sealed class SentenceQueueAction {
  const SentenceQueueAction();
}

/// 播放指定章节与句子。
class PlaySentenceAction extends SentenceQueueAction {
  const PlaySentenceAction({
    required this.chapterIndex,
    required this.sentenceIndex,
    required this.epoch,
  });

  final int chapterIndex;
  final int sentenceIndex;
  final int epoch;
}

/// 当前章已结束且存在后续章节，需加载下一章（从 [nextChapterIndex] 开始向后探测非空章）。
class LoadNextChapterAction extends SentenceQueueAction {
  const LoadNextChapterAction({
    required this.nextChapterIndex,
    required this.epoch,
  });

  final int nextChapterIndex;
  final int epoch;
}

/// 已到达全书末尾（或后续章节均为空）。
class ReachedBookEndAction extends SentenceQueueAction {
  const ReachedBookEndAction();
}

/// 连续失败达到熔断阈值，安全停止播放。
class StopOnTooManyFailuresAction extends SentenceQueueAction {
  const StopOnTooManyFailuresAction(this.consecutiveFailures);

  final int consecutiveFailures;
}

/// 回调携带的 epoch 已过期，应直接忽略。
class IgnoreStaleEpochAction extends SentenceQueueAction {
  const IgnoreStaleEpochAction();
}

/// 纯 Dart、零 IO 的听书连播状态机。
///
/// 负责维护当前章节/句子索引、并发抢占 `epoch`、自动续播开关、
/// 单句失败跳过与连续失败熔断、章末切章与空章节跳过逻辑。
class SentenceQueue {
  SentenceQueue({this.maxConsecutiveSkips = defaultMaxConsecutiveSkips});

  static const int defaultMaxConsecutiveSkips = 5;

  final int maxConsecutiveSkips;

  int _chapterIndex = 0;
  int _sentenceIndex = 0;
  int _sentenceCount = 0;
  int _chapterCount = 0;
  int _epoch = 0;
  int _consecutiveFailures = 0;
  bool shouldAutoAdvance = false;
  bool isCompleting = false;

  int get chapterIndex => _chapterIndex;
  int get sentenceIndex => _sentenceIndex;
  int get sentenceCount => _sentenceCount;
  int get chapterCount => _chapterCount;
  int get epoch => _epoch;
  int get consecutiveFailures => _consecutiveFailures;

  bool get hasNextChapter => _chapterIndex + 1 < _chapterCount;
  bool get canSkipPrevious => _sentenceIndex > 0;
  bool canAdvanceFrom(int index) =>
      index < _sentenceCount - 1 || hasNextChapter;
  bool get canAdvanceFromCurrent => canAdvanceFrom(_sentenceIndex);
  bool isCurrentEpoch(int epoch) => epoch == _epoch;

  /// 递增并返回一个新的抢占令牌。
  int bumpEpoch() => ++_epoch;

  /// 加载新书或切换到指定章节/句子，重置失败计数并递增 epoch。
  int setPosition({
    required int chapterIndex,
    required int sentenceCount,
    required int chapterCount,
    int sentenceIndex = 0,
  }) {
    final int nextEpoch = bumpEpoch();
    _chapterIndex = chapterIndex;
    _sentenceCount = sentenceCount < 0 ? 0 : sentenceCount;
    _chapterCount = chapterCount < 0 ? 0 : chapterCount;
    _sentenceIndex = sentenceIndex < 0 ? 0 : sentenceIndex;
    _consecutiveFailures = 0;
    return nextEpoch;
  }

  /// 手动跳转到当前章的指定句；越界返回 null。
  int? jumpTo(int index) {
    if (index < 0 || index >= _sentenceCount) return null;
    final int nextEpoch = bumpEpoch();
    _sentenceIndex = index;
    _consecutiveFailures = 0;
    return nextEpoch;
  }

  /// 单句合成/起播成功：清零连续失败计数，并按当前位置更新自动续播标记。
  bool onSentenceSucceeded(int epoch) {
    if (!isCurrentEpoch(epoch)) return false;
    _consecutiveFailures = 0;
    shouldAutoAdvance = canAdvanceFrom(_sentenceIndex);
    return true;
  }

  /// 单句合成/播放失败：递增失败计数，决定跳过下一句、切章或熔断停止。
  SentenceQueueAction onSentenceFailed(int epoch) {
    if (!isCurrentEpoch(epoch)) return const IgnoreStaleEpochAction();

    _consecutiveFailures++;
    if (_consecutiveFailures >= maxConsecutiveSkips) {
      shouldAutoAdvance = false;
      return StopOnTooManyFailuresAction(_consecutiveFailures);
    }

    if (_sentenceIndex < _sentenceCount - 1) {
      _sentenceIndex += 1;
      return PlaySentenceAction(
        chapterIndex: _chapterIndex,
        sentenceIndex: _sentenceIndex,
        epoch: epoch,
      );
    }

    shouldAutoAdvance = false;
    if (hasNextChapter) {
      return LoadNextChapterAction(
        nextChapterIndex: _chapterIndex + 1,
        epoch: epoch,
      );
    }
    return const ReachedBookEndAction();
  }

  /// 单句合成失败但应重试当前句（例如远端被抢占取消后返回空音频）。
  ///
  /// 与 [onSentenceFailed] 不同，这里不推进句子索引——网络抖动/抢占取消属于
  /// 可恢复错误，跳过当前句会让用户直接漏听这一句。累计到阈值后熔断，避免死循环。
  SentenceQueueAction onSentenceRetry(int epoch) {
    if (!isCurrentEpoch(epoch)) return const IgnoreStaleEpochAction();

    _consecutiveFailures++;
    if (_consecutiveFailures >= maxConsecutiveSkips) {
      shouldAutoAdvance = false;
      return StopOnTooManyFailuresAction(_consecutiveFailures);
    }

    return PlaySentenceAction(
      chapterIndex: _chapterIndex,
      sentenceIndex: _sentenceIndex,
      epoch: epoch,
    );
  }

  /// 当前句自然播完：推进下一句、触发章末切章或到达书末。
  SentenceQueueAction onSentenceCompleted(int epoch) {
    if (!isCurrentEpoch(epoch)) return const IgnoreStaleEpochAction();

    if (_sentenceIndex < _sentenceCount - 1) {
      _sentenceIndex += 1;
      return PlaySentenceAction(
        chapterIndex: _chapterIndex,
        sentenceIndex: _sentenceIndex,
        epoch: epoch,
      );
    }

    if (hasNextChapter) {
      return LoadNextChapterAction(
        nextChapterIndex: _chapterIndex + 1,
        epoch: epoch,
      );
    }

    shouldAutoAdvance = false;
    return const ReachedBookEndAction();
  }

  /// 章节推进探测：若候选章节为空（或加载失败）则继续向后跳过，
  /// 直到找到非空章节并定位到第 0 句，或越界到达书末。
  SentenceQueueAction resolveChapterCandidate({
    required int candidateChapterIndex,
    required int candidateSentenceCount,
    required int epoch,
  }) {
    if (!isCurrentEpoch(epoch)) return const IgnoreStaleEpochAction();

    if (candidateSentenceCount > 0) {
      _chapterIndex = candidateChapterIndex;
      _sentenceCount = candidateSentenceCount;
      _sentenceIndex = 0;
      _consecutiveFailures = 0;
      return PlaySentenceAction(
        chapterIndex: candidateChapterIndex,
        sentenceIndex: 0,
        epoch: epoch,
      );
    }

    final int next = candidateChapterIndex + 1;
    if (next < _chapterCount) {
      return LoadNextChapterAction(nextChapterIndex: next, epoch: epoch);
    }

    shouldAutoAdvance = false;
    return const ReachedBookEndAction();
  }
}
