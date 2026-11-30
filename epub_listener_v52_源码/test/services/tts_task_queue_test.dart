import 'dart:async';

import 'package:epub_listener/services/tts_task_queue.dart';
import 'package:epub_listener/services/tts_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('串行执行，同优先级 FIFO，高优先级先于后台队列', () async {
    final TtsTaskQueue queue = TtsTaskQueue();
    final Completer<int> running = Completer<int>();
    final List<int> order = <int>[];
    final Future<int> first = queue.add(() => running.future);
    Future<int> add(int n, {bool high = true}) => queue.add(() async {
          order.add(n);
          return n;
        }, highPriority: high);
    final Future<int> low1 = add(1, high: false);
    final Future<int> high1 = add(2);
    final Future<int> high2 = add(3);
    final Future<int> low2 = add(4, high: false);
    expect(order, isEmpty);
    running.complete(0);
    expect(await Future.wait(<Future<int>>[first, low1, high1, high2, low2]),
        <int>[0, 1, 2, 3, 4]);
    expect(order, <int>[2, 3, 1, 4]);
  });

  test('cancelPending 保留运行任务与低优先级任务，可继续加入高优先级任务', () async {
    final TtsTaskQueue queue = TtsTaskQueue();
    final Completer<int> running = Completer<int>();
    final Future<int> first = queue.add(() => running.future);
    final Future<int> high = queue.add(() async => 1);
    final Future<int> low = queue.add(() async => 2, highPriority: false);
    final Future<void> cancelled =
        expectLater(high, throwsA(isA<TtsCancelledException>()));
    queue.cancelPending();
    final Future<int> next = queue.add(() async => 3);
    running.complete(0);
    await cancelled;
    expect(await first, 0);
    expect(await low, 2);
    expect(await next, 3);
  });

  test('关闭同时收尾运行和两种排队任务，旧 drain 不影响新代队列', () async {
    final TtsTaskQueue old = TtsTaskQueue();
    final Completer<int> blocked = Completer<int>();
    final List<Future<int>> tasks = <Future<int>>[
      old.add(() => blocked.future),
      old.add(() async => 1),
      old.add(() async => 2, highPriority: false),
    ];
    final List<Future<void>> errors = tasks
        .map((Future<int> task) => expectLater(task, throwsStateError))
        .toList();
    old.close(StateError('closed'));
    await Future.wait(errors);
    await expectLater(old.add(() async => 3), throwsStateError);
    final TtsTaskQueue next = TtsTaskQueue();
    final Completer<int> fresh = Completer<int>();
    final Future<int> active = next.add(() => fresh.future);
    bool secondStarted = false;
    final Future<int> second = next.add(() async {
      secondStarted = true;
      return 5;
    });
    blocked.completeError(StateError('late worker failure'));
    await Future<void>.delayed(Duration.zero);
    expect(secondStarted, isFalse);
    fresh.complete(4);
    expect(await active, 4);
    expect(await second, 5);
  });

  test('同步和异步失败后队列继续执行', () async {
    final TtsTaskQueue queue = TtsTaskQueue();
    await expectLater(
        queue.add<int>(() => throw StateError('sync')), throwsStateError);
    await expectLater(
        queue.add<int>(() => Future<int>.error(StateError('async'))),
        throwsStateError);
    expect(await queue.add(() async => 7), 7);
  });
}
