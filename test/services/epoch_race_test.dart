import 'dart:async';

import 'package:epub_listener/models/playback_progress.dart';
import 'package:epub_listener/services/playback_progress_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stale queued progress write is dropped before it starts', () async {
    final Completer<void> firstWriteStarted = Completer<void>();
    final Completer<void> releaseFirstWrite = Completer<void>();
    final List<int> persistedSentences = <int>[];
    final PlaybackProgressCoordinator coordinator = PlaybackProgressCoordinator(
      saveProgress: (PlaybackProgress progress) async {
        if (progress.sentenceIndex == 0) {
          firstWriteStarted.complete();
          await releaseFirstWrite.future;
        }
        persistedSentences.add(progress.sentenceIndex);
      },
    );
    bool firstIsCurrent = true;
    final PlaybackProgress first = PlaybackProgress(
      bookId: 'book', chapterIndex: 0, sentenceIndex: 0,
      speed: 1, speakerId: 0, updatedAt: 1,
    );
    final PlaybackProgress second = PlaybackProgress(
      bookId: 'book', chapterIndex: 0, sentenceIndex: 2,
      speed: 1, speakerId: 0, updatedAt: 2,
    );

    final Future<void> staleSave = coordinator.save(
      first, isStillValid: () => firstIsCurrent,
    );
    await firstWriteStarted.future;
    firstIsCurrent = false;
    final Future<void> currentSave = coordinator.save(second);
    releaseFirstWrite.complete();
    await Future.wait<void>(<Future<void>>[staleSave, currentSave]);

    expect(persistedSentences, <int>[0, 2]);
  });

  test('invalidated queued write never reaches persistence', () async {
    final Completer<void> gateStarted = Completer<void>();
    final Completer<void> releaseGate = Completer<void>();
    final List<int> persistedSentences = <int>[];
    final PlaybackProgressCoordinator coordinator = PlaybackProgressCoordinator(
      saveProgress: (PlaybackProgress progress) async {
        if (progress.sentenceIndex == 0) {
          gateStarted.complete();
          await releaseGate.future;
        }
        persistedSentences.add(progress.sentenceIndex);
      },
    );
    final PlaybackProgress gate = PlaybackProgress(
      bookId: 'book', chapterIndex: 0, sentenceIndex: 0,
      speed: 1, speakerId: 0, updatedAt: 1,
    );
    final PlaybackProgress stale = PlaybackProgress(
      bookId: 'book', chapterIndex: 0, sentenceIndex: 1,
      speed: 1, speakerId: 0, updatedAt: 2,
    );
    bool valid = true;
    final Future<void> first = coordinator.save(gate);
    await gateStarted.future;
    final Future<void> queued = coordinator.save(stale, isStillValid: () => valid);
    valid = false;
    releaseGate.complete();
    await Future.wait<void>(<Future<void>>[first, queued]);

    expect(persistedSentences, <int>[0]);
  });
}
