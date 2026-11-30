import 'package:epub_listener/services/sentence_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SentenceQueue 状态机', () {
    test('单句失败跳过并在下一句成功后清零失败计数', () {
      final SentenceQueue queue = SentenceQueue();
      final int epoch = queue.setPosition(
        chapterIndex: 0,
        sentenceCount: 5,
        chapterCount: 2,
        sentenceIndex: 1,
      );

      final SentenceQueueAction failAction = queue.onSentenceFailed(epoch);
      expect(failAction, isA<PlaySentenceAction>());
      final PlaySentenceAction playNext = failAction as PlaySentenceAction;
      expect(playNext.sentenceIndex, 2);
      expect(queue.consecutiveFailures, 1);

      expect(queue.onSentenceSucceeded(epoch), isTrue);
      expect(queue.consecutiveFailures, 0);
      expect(queue.shouldAutoAdvance, isTrue);
    });

    test('连续失败达到 5 次触发熔断停止', () {
      final SentenceQueue queue = SentenceQueue(maxConsecutiveSkips: 5);
      final int epoch = queue.setPosition(
        chapterIndex: 0,
        sentenceCount: 10,
        chapterCount: 1,
        sentenceIndex: 0,
      );

      for (int i = 0; i < 4; i++) {
        final SentenceQueueAction action = queue.onSentenceFailed(epoch);
        expect(action, isA<PlaySentenceAction>());
      }

      final SentenceQueueAction stopAction = queue.onSentenceFailed(epoch);
      expect(stopAction, isA<StopOnTooManyFailuresAction>());
      expect(
          (stopAction as StopOnTooManyFailuresAction).consecutiveFailures, 5);
      expect(queue.shouldAutoAdvance, isFalse);
    });

    test('章末自动切章与全书结束判定', () {
      final SentenceQueue queue = SentenceQueue();
      final int epoch = queue.setPosition(
        chapterIndex: 0,
        sentenceCount: 2,
        chapterCount: 2,
        sentenceIndex: 1,
      );

      final SentenceQueueAction nextChap = queue.onSentenceCompleted(epoch);
      expect(nextChap, isA<LoadNextChapterAction>());
      expect((nextChap as LoadNextChapterAction).nextChapterIndex, 1);

      final int lastEpoch = queue.setPosition(
        chapterIndex: 1,
        sentenceCount: 2,
        chapterCount: 2,
        sentenceIndex: 1,
      );
      final SentenceQueueAction endAction =
          queue.onSentenceCompleted(lastEpoch);
      expect(endAction, isA<ReachedBookEndAction>());
      expect(queue.shouldAutoAdvance, isFalse);
    });

    test('空章节自动跳过直到非空章节或书末', () {
      final SentenceQueue queue = SentenceQueue();
      final int epoch = queue.setPosition(
        chapterIndex: 0,
        sentenceCount: 1,
        chapterCount: 4,
        sentenceIndex: 0,
      );

      // 章 1 为空 -> 继续探测章 2
      final SentenceQueueAction skip1 = queue.resolveChapterCandidate(
        candidateChapterIndex: 1,
        candidateSentenceCount: 0,
        epoch: epoch,
      );
      expect(skip1, isA<LoadNextChapterAction>());
      expect((skip1 as LoadNextChapterAction).nextChapterIndex, 2);

      // 章 2 也为空 -> 继续探测章 3
      final SentenceQueueAction skip2 = queue.resolveChapterCandidate(
        candidateChapterIndex: 2,
        candidateSentenceCount: 0,
        epoch: epoch,
      );
      expect(skip2, isA<LoadNextChapterAction>());
      expect((skip2 as LoadNextChapterAction).nextChapterIndex, 3);

      // 章 3 非空 -> 定位到第 3 章第 0 句
      final SentenceQueueAction hit = queue.resolveChapterCandidate(
        candidateChapterIndex: 3,
        candidateSentenceCount: 5,
        epoch: epoch,
      );
      expect(hit, isA<PlaySentenceAction>());
      final PlaySentenceAction play = hit as PlaySentenceAction;
      expect(play.chapterIndex, 3);
      expect(play.sentenceIndex, 0);

      // 若最后全是空章 -> 到达书末
      final SentenceQueueAction allEmpty = queue.resolveChapterCandidate(
        candidateChapterIndex: 3,
        candidateSentenceCount: 0,
        epoch: epoch,
      );
      expect(allEmpty, isA<ReachedBookEndAction>());
    });

    test('Epoch 防竞态：旧 epoch 的回调被忽略', () {
      final SentenceQueue queue = SentenceQueue();
      final int oldEpoch = queue.setPosition(
        chapterIndex: 0,
        sentenceCount: 5,
        chapterCount: 2,
        sentenceIndex: 0,
      );
      final int? newEpoch = queue.jumpTo(3);
      expect(newEpoch, isNotNull);
      expect(newEpoch, greaterThan(oldEpoch));
      expect(queue.sentenceIndex, 3);

      expect(
          queue.onSentenceCompleted(oldEpoch), isA<IgnoreStaleEpochAction>());
      expect(queue.onSentenceFailed(oldEpoch), isA<IgnoreStaleEpochAction>());
      expect(queue.onSentenceSucceeded(oldEpoch), isFalse);
      expect(queue.sentenceIndex, 3);
    });
  });
}
