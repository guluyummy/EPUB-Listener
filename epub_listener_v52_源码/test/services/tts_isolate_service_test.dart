import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:epub_listener/services/tts_isolate_service.dart';
import 'package:epub_listener/services/tts_worker.dart';
import 'package:flutter_test/flutter_test.dart';

class _Worker implements TtsWorker {
  final Completer<Map<String, dynamic>> audio =
      Completer<Map<String, dynamic>>();
  Object? initializationError;
  Completer<void>? initializationGate;
  int sent = 0;
  bool disposed = false;

  @override
  Future<Map<String, dynamic>> initialize(KokoroModelConfig config) async {
    await initializationGate?.future;
    if (initializationError != null) throw initializationError!;
    return <String, dynamic>{'sampleRate': 16000, 'numSpeakers': 1};
  }

  @override
  Future<T> send<T>(String command, dynamic payload) {
    sent++;
    return audio.future.then((Map<String, dynamic> value) => value as T);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  void close(Object error) => disposed = true;

  void complete() => audio.complete(<String, dynamic>{
        'text': '测试',
        'wavBytes': Uint8List(46),
        'sampleRate': 16000,
        'durationMs': 1,
      });
}

void main() {
  late Directory directory;
  late KokoroModelConfig config;
  const TtsRequest request = TtsRequest(text: '测试', speakerId: 0, speed: 1);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tts_service_test_');
    for (final String name in KokoroModelConfig.matchaRequiredFiles) {
      await File('${directory.path}/$name').writeAsString('');
    }
    await Directory('${directory.path}/${KokoroModelConfig.dataDirName}')
        .create();
    config = KokoroModelConfig(modelDir: directory.path);
  });
  tearDown(() => directory.delete(recursive: true));

  test('初始化失败释放 worker，可重试且保留公开 getters', () async {
    final _Worker failed = _Worker()..initializationError = StateError('init');
    final _Worker good = _Worker();
    final List<_Worker> workers = <_Worker>[failed, good];
    final TtsIsolateService service =
        TtsIsolateService.withWorkerFactory(() => workers.removeAt(0));
    await expectLater(service.initialize(config), throwsStateError);
    expect(failed.disposed, isTrue);
    expect(service.isInitialized, isFalse);
    await service.initialize(config);
    expect(service.isInitialized, isTrue);
    expect(service.sampleRate, 16000);
    expect(service.numSpeakers, 1);
    await service.initialize(config);
    expect(good.disposed, isFalse);
    await service.dispose();
    expect(good.disposed, isTrue);
  });

  test('并发 initialize 按顺序执行，相同配置只创建一个 worker', () async {
    final _Worker worker = _Worker();
    int created = 0;
    final TtsIsolateService service = TtsIsolateService.withWorkerFactory(() {
      created++;
      return worker;
    });
    await Future.wait(<Future<void>>[
      service.initialize(config),
      service.initialize(config),
    ]);
    expect(created, 1);
    expect(service.isInitialized, isTrue);
    await service.dispose();
  });

  test('dispose 立即停止接受任务并收尾运行和排队任务', () async {
    final _Worker worker = _Worker();
    final TtsIsolateService service =
        TtsIsolateService.withWorkerFactory(() => worker);
    await service.initialize(config);
    int perfSamples = 0;
    service.onPerfSample = (chars, duration) => perfSamples++;
    final List<Future<TtsResult>> tasks = <Future<TtsResult>>[
      service.synthesize(request),
      service.synthesize(request),
      service.synthesize(request, highPriority: false),
    ];
    final List<Future<void>> errors = tasks
        .map((Future<TtsResult> task) => expectLater(task, throwsStateError))
        .toList();
    final Future<void> disposing = service.dispose();
    expect(service.isInitialized, isFalse);
    await expectLater(service.synthesize(request), throwsStateError);
    await Future.wait(errors);
    await disposing;
    worker.complete();
    await Future<void>.delayed(Duration.zero);
    expect(worker.sent, 1);
    expect(perfSamples, 0);
  });

  test('重载时旧 worker 晚到结果不会执行新代队列或回调', () async {
    final _Worker old = _Worker();
    final _Worker fresh = _Worker();
    final List<_Worker> workers = <_Worker>[old, fresh];
    final TtsIsolateService service =
        TtsIsolateService.withWorkerFactory(() => workers.removeAt(0));
    await service.initialize(config);
    final Future<TtsResult> running = service.synthesize(request);
    final Future<TtsResult> queued =
        service.synthesize(request, highPriority: false);
    final Future<void> runningError = expectLater(running, throwsStateError);
    final Future<void> queuedError = expectLater(queued, throwsStateError);
    await service.initialize(
      KokoroModelConfig(modelDir: directory.path, numThreads: 2),
    );
    await Future.wait(<Future<void>>[runningError, queuedError]);
    final Future<TtsResult> next = service.synthesize(request);
    old.complete();
    await Future<void>.delayed(Duration.zero);
    expect(old.sent, 1);
    expect(fresh.sent, 1);
    fresh.complete();
    expect((await next).sampleRate, 16000);
    await service.dispose();
  });

  test('初始化尚未结束时 dispose 阻止旧初始化发布状态', () async {
    final _Worker worker = _Worker()..initializationGate = Completer<void>();
    final TtsIsolateService service =
        TtsIsolateService.withWorkerFactory(() => worker);
    final Future<void> initializing = service.initialize(config);
    final Future<void> failure = expectLater(initializing, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    final Future<void> disposing = service.dispose();
    worker.initializationGate!.complete();
    await failure;
    await disposing;
    expect(service.isInitialized, isFalse);
    expect(worker.disposed, isTrue);
  });
}
