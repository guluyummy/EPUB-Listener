import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../utils/wav_util.dart';

import '../models/book.dart';
import '../models/playback_progress.dart';
import '../models/sentence_unit.dart';
import '../models/tts_api_config.dart';
import 'audio_chapter_cache_helper.dart';
import 'audio_perf_tracker.dart';
import 'chapter_cache_manager.dart';
import 'dual_player_controller.dart';
import 'online_stream_audio_source.dart';
import 'online_tts_service.dart';
import 'playback_progress_coordinator.dart';
import 'sentence_queue.dart';
import 'sleep_timer_controller.dart';
import 'tts_isolate_service.dart';
import 'wav_cache_coordinator.dart';
import 'wav_cache_naming.dart';

export 'audio_perf_tracker.dart' show TtsPerfStats;
export 'chapter_cache_manager.dart' show ChapterCacheState;
export 'sleep_timer_controller.dart' show SleepTimerState;

/// 听书音频处理器：整合 just_audio 播放、连播队列与音频控制。
class BookAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  BookAudioHandler({
    required TtsIsolateService ttsService,
    OnlineTtsService? onlineTtsService,
    AudioPlayer? player,
    AudioPlayer? standbyPlayer,
    PlaybackProgressCoordinator? progressCoordinator,
  })  : _tts = ttsService,
        _onlineTts = onlineTtsService ?? OnlineTtsService(),
        _progressCoordinator =
            progressCoordinator ?? PlaybackProgressCoordinator() {
    _sleepTimer = SleepTimerController(onTimeout: pause);
    _players = DualPlayerController(
      player: player,
      standbyPlayer: standbyPlayer,
      onActivePlayerState: _handlePlayerState,
      onActiveDuration: _handleDuration,
    );
    _tts.onPerfSample = _recordPerfSample;
    _players.bind();
    _bindIosAudioSessionChannel();
  }

  static const MethodChannel _iosSessionChannel =
      MethodChannel('com.epub_listener/audio_session');
  bool _wasPlayingBeforeInterruption = false;

  void _bindIosAudioSessionChannel() {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      _iosSessionChannel.setMethodCallHandler((MethodCall call) async {
        switch (call.method) {
          case 'onInterruptionBegan':
            _wasPlayingBeforeInterruption = isPlaying;
            if (isPlaying) await pause();
            break;
          case 'onInterruptionEnded':
            final bool shouldResume =
                (call.arguments as Map?)?['shouldResume'] == true;
            if (_wasPlayingBeforeInterruption &&
                shouldResume &&
                _book != null) {
              _wasPlayingBeforeInterruption = false;
              await play();
            } else {
              _wasPlayingBeforeInterruption = false;
            }
            break;
          case 'onRouteOldDeviceUnavailable':
            if (isPlaying) await pause();
            break;
        }
      });
    } catch (_) {
      // 单元测试环境未绑定 FlutterBinaryMessenger 时忽略。
    }
  }

  void _recordPerfSample(int chars, int durationMs) {
    final TtsPerfStats? sample =
        AudioPerfTracker.buildSample(chars, durationMs);
    if (sample != null) perfStatsNotifier.value = sample;
  }

  final TtsIsolateService _tts;
  final OnlineTtsService _onlineTts;
  late final DualPlayerController _players;
  final PlaybackProgressCoordinator _progressCoordinator;
  final WavCacheCoordinator _wavCache = WavCacheCoordinator();
  final ChapterCacheManager _cacheManager = ChapterCacheManager();
  final SentenceQueue _queue = SentenceQueue();
  late final SleepTimerController _sleepTimer;

  TtsApiConfig _apiConfig = const TtsApiConfig();

  // ---------- 供 UI 订阅的状态 ----------
  final ValueNotifier<int> currentSentenceIndexNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> chapterIndexNotifier = ValueNotifier<int>(0);
  final ValueNotifier<double> speedNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> playingNotifier = ValueNotifier<bool>(false);
  // 仅供流光展示，保留 playingNotifier 原有的播放控制语义。
  final ValueNotifier<bool> readingAudioNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> previewAudioNotifier = ValueNotifier<bool>(false);
  bool _isPreviewSource = false;
  final ValueNotifier<Book?> activeBookNotifier = ValueNotifier<Book?>(null);
  final ValueNotifier<TtsPerfStats?> perfStatsNotifier =
      ValueNotifier<TtsPerfStats?>(null);
  final ValueNotifier<String?> lastErrorNotifier = ValueNotifier<String?>(null);
  ValueNotifier<ChapterCacheState> get chapterCacheNotifier =>
      _cacheManager.notifier;
  ValueNotifier<SleepTimerState> get sleepTimerNotifier => _sleepTimer.notifier;

  int get currentSentenceIndex => currentSentenceIndexNotifier.value;
  int get currentChapterIndex => chapterIndexNotifier.value;
  double get speed => speedNotifier.value;
  bool get isPlaying => playingNotifier.value;
  int get speakerId => _speakerId;
  int get sentenceCount => _sentences.length;
  Book? get activeBook => _book;

  // ---------- 播放上下文 ----------
  Book? _book;
  List<SentenceUnit> _sentences = const <SentenceUnit>[];
  int _speakerId = KokoroModelConfig.defaultSpeakerId;
  bool _isForegroundPrefetching = false;
  bool _appInBackground = false;

  /// 更新 App 前后台状态（Matcha 与在线引擎均支持后台连续合成与播放）。
  void setAppInBackground(bool inBackground) {
    if (_appInBackground == inBackground) return;
    _appInBackground = inBackground;
    debugPrint('[Audio] App 生命周期变更: inBackground=$inBackground');
  }

  int get _currentIndex => _queue.sentenceIndex;
  int get _chapterIndex => _queue.chapterIndex;
  int get _epoch => _queue.epoch;
  bool get _shouldAutoAdvance => _queue.shouldAutoAdvance;
  set _shouldAutoAdvance(bool value) => _queue.shouldAutoAdvance = value;
  int? _completingEpoch;

  Future<List<String>> Function(Book book, int chapterIndex)? _chapterLoader;
  AudioDenoiseLevel _denoiseLevel = AudioDenoiseLevel.light;

  // ============================================================
  // 初始化与状态配置
  // ============================================================

  /// 设置音频去噪档位，新合成的句子立即生效。
  void setDenoiseLevel(AudioDenoiseLevel level) {
    if (_denoiseLevel == level) return;
    _denoiseLevel = level;
    _queue.bumpEpoch();
    _cancelPrefetch();
    _wavCache.clearMemory();
    _resetCacheState();
  }

  /// 注入章节加载器（避免 services 层反向依赖 models 层）。
  void setChapterLoader(
    Future<List<String>> Function(Book book, int chapterIndex) loader,
  ) {
    _chapterLoader = loader;
  }

  /// 更新在线 TTS 配置（切换本地/API 或参数变化时使缓存失效）。
  void updateApiConfig(TtsApiConfig config) {
    final bool modeChanged = _apiConfig.mode != config.mode;
    _apiConfig = config;
    _queue.bumpEpoch();
    _cancelPrefetch();
    _wavCache.clearMemory();
    _resetCacheState();
    if (modeChanged) {
      _book = null;
      activeBookNotifier.value = null;
      unawaited(stop());
    }
  }

  bool get _isTtsAvailable =>
      _apiConfig.isApiMode ? _apiConfig.isApiReady : _tts.isInitialized;

  /// 加载一本书并开始播放指定章节/句子。
  Future<void> loadBook({
    required Book book,
    required List<String> sentences,
    required int chapterIndex,
    required int sentenceIndex,
    required PlaybackProgress? resume,
  }) async {
    _book = book;
    activeBookNotifier.value = book;
    _speakerId = resume?.speakerId ?? _speakerId;
    final double targetSpeed = resume?.speed ?? speedNotifier.value;
    final int newEpoch = await _activateChapter(
      chapterIndex: chapterIndex,
      sentences: sentences,
      sentenceIndex: sentenceIndex,
      speedOverride: targetSpeed,
    );
    debugPrint(
      '[Audio] 加载书籍: ${book.title} 章$chapterIndex 句$sentenceIndex epoch=$newEpoch',
    );
  }

  /// 切换章节（抢占旧任务）。
  Future<void> switchChapter({
    required int chapterIndex,
    required List<String> sentences,
    int sentenceIndex = 0,
  }) async {
    final int newEpoch = await _activateChapter(
      chapterIndex: chapterIndex,
      sentences: sentences,
      sentenceIndex: sentenceIndex,
    );
    debugPrint('[Audio] 切换章节: $chapterIndex epoch=$newEpoch');
  }

  Future<int> _activateChapter({
    required int chapterIndex,
    required List<String> sentences,
    required int sentenceIndex,
    double? speedOverride,
  }) async {
    _sentences = SentenceUnit.fromList(sentences);
    final int newEpoch = _queue.setPosition(
      chapterIndex: chapterIndex,
      sentenceCount: _sentences.length,
      chapterCount: _book?.chapters.length ?? 0,
      sentenceIndex: sentenceIndex,
    );
    _cancelPrefetch();

    _wavCache.clearMemory();
    chapterIndexNotifier.value = chapterIndex;
    _publishSentenceIndex();
    if (speedOverride != null) {
      await setSpeed(speedOverride);
    }

    if (!_isCurrentEpoch(newEpoch)) return newEpoch;
    _updateQueue(chapterIndex);
    final Book? book = _book;
    if (book != null) {
      _wavCache.purgeOtherChapters(
        book.id,
        chapterIndex,
        protectedChapters: _cacheManager.protectedChaptersOf(book.id),
        isStillValid: () => _isCurrentEpoch(newEpoch),
      );
    }
    _resetCacheState();
    await _playCurrent(newEpoch);
    return newEpoch;
  }

  /// 切换音色（抢占旧任务，所有缓存失效）。
  Future<void> setSpeakerId(int speakerId) async {
    if (_speakerId == speakerId) return;
    final int newEpoch = _queue.bumpEpoch();
    _cancelPrefetch();
    _speakerId = speakerId;
    _wavCache.clearMemory();
    _cacheManager.clearProtectedChapters();
    _resetCacheState();
    await _playCurrent(newEpoch);
    debugPrint('[Audio] 切换音色: $speakerId epoch=$newEpoch');
  }

  void _handlePlayerState(PlayerState state) {
    final bool playing =
        state.playing && state.processingState != ProcessingState.completed;
    playingNotifier.value = playing;
    final bool audible =
        state.playing && state.processingState == ProcessingState.ready;
    readingAudioNotifier.value = audible && !_isPreviewSource;
    previewAudioNotifier.value = audible && _isPreviewSource;

    playbackState.add(playbackState.value.copyWith(
      controls: <MediaControl>[
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const <MediaAction>{MediaAction.setSpeed},
      androidCompactActionIndices: const <int>[0, 1, 2],
      processingState: _mapProcessingState(state.processingState),
      playing: playing,
      speed: speedNotifier.value,
      queueIndex: _currentIndex,
    ));

    if (state.processingState == ProcessingState.completed &&
        _shouldAutoAdvance) {
      debugPrint(
        '[Audio] 音频播放结束回调: 章$_chapterIndex 段$_currentIndex (触发自动续播)',
      );
      _shouldAutoAdvance = false;
      unawaited(handleSentenceCompleted());
    }
  }

  void _handleDuration(Duration? duration) {
    final MediaItem? item = mediaItem.value;
    if (item == null || duration == null) return;
    mediaItem.add(item.copyWith(duration: duration));
  }

  AudioProcessingState _mapProcessingState(ProcessingState state) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  // ============================================================
  // 播放控制（AudioHandler 覆写）
  // ============================================================

  @override
  Future<void> play() async {
    _shouldAutoAdvance = _canAdvanceFrom(_currentIndex);
    unawaited(_players.startKeepAlive());
    if (_players.isCurrentIdleOrCompleted &&
        _book != null &&
        _sentences.isNotEmpty) {
      debugPrint('[Audio] 播放器处于 idle/completed，从当前段重新起播: 段$_currentIndex');
      await _playCurrent(_queue.bumpEpoch());
      return;
    }
    // just_audio 的 play() 会等到整段音频播完才返回，不能 await 阻塞调用方。
    _players.play();
  }

  @override
  Future<void> pause() async {
    _shouldAutoAdvance = false;
    final int epoch = _queue.bumpEpoch();
    _cancelPrefetch();
    await _players.stopKeepAlive();
    if (!_isCurrentEpoch(epoch)) return;
    await _players.pause();
  }

  /// 在「播放 / 暂停」之间切换（供迷你播放条等外部控件调用）。
  Future<void> togglePlayPause() async {
    if (isPlaying) {
      await pause();
    } else if (_book != null) {
      await play();
    }
  }

  @override
  Future<void> stop() async {
    _shouldAutoAdvance = false;
    // 使所有尚未完成的合成/播放任务失效，避免 stop 后旧任务重新起播。
    final int epoch = _queue.bumpEpoch();
    _cacheManager.stop();
    _cancelPrefetch();
    await _players.stopKeepAlive();
    if (!_isCurrentEpoch(epoch)) return;
    await _players.stop();
    if (!_isCurrentEpoch(epoch)) return;
    playingNotifier.value = false;
    readingAudioNotifier.value = false;
    previewAudioNotifier.value = false;
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
  }

  /// 若当前加载的书籍被删除，则停止播放并清空迷你播放条状态。
  Future<void> clearBookIfActive(String bookId) async {
    if (_book?.id != bookId) return;
    _book = null;
    activeBookNotifier.value = null;
    await stop();
  }

  @override
  Future<void> seek(Duration position) => _players.seek(position);

  @override
  Future<void> setSpeed(double speed) async {
    final int epoch = _epoch;
    speedNotifier.value = speed;
    await _players.setSpeed(speed);
    if (!_isCurrentEpoch(epoch) || speedNotifier.value != speed) return;
    playbackState.add(playbackState.value.copyWith(speed: speed));
    debugPrint('[Audio] 倍速调整: $speed');
  }

  @override
  Future<void> skipToPrevious() async {
    if (_currentIndex <= 0) return;
    await _jumpWithPreempt(_currentIndex - 1);
  }

  @override
  Future<void> skipToNext() async {
    if (_currentIndex >= _sentences.length - 1) {
      if (_hasNextChapter) await _advanceToNextChapter();
      return;
    }
    await _jumpWithPreempt(_currentIndex + 1);
  }

  Future<void> jumpToSentence(int index) async {
    if (index < 0 || index >= _sentences.length) return;
    await _jumpWithPreempt(index);
  }

  @override
  Future<void> skipToQueueItem(int index) => jumpToSentence(index);

  Future<void> _jumpWithPreempt(int index) async {
    final int? newEpoch = _queue.jumpTo(index);
    if (newEpoch == null) return;
    _cancelPrefetch();
    _publishSentenceIndex();
    // 立即停止当前正在播放的旧音频，确保点击段落秒级响应切换。
    await _players.stop();
    await _playCurrent(newEpoch);
  }

  // ============================================================
  // 播放与连播状态机
  // ============================================================

  @visibleForTesting
  Future<void> handleSentenceCompleted() async {
    final int epoch = _epoch;
    if (_completingEpoch == epoch) return;
    _completingEpoch = epoch;
    try {
      await _progressCoordinator.save(
        currentProgress(),
        isStillValid: () => _isCurrentEpoch(epoch),
      );
      if (!_isCurrentEpoch(epoch)) return;
      await onSentenceFinished(epoch);
      if (!_isCurrentEpoch(epoch)) return;

      if (!_queue.canAdvanceFromCurrent &&
          sleepTimerNotifier.value.afterChapter) {
        debugPrint('[Audio] 睡眠定时（播完本章）触发，停止播放');
        cancelSleepTimer();
        _shouldAutoAdvance = false;
        await pause();
        return;
      }

      if (_currentIndex >= _sentences.length - 1 &&
          sleepTimerNotifier.value.afterChapter) {
        debugPrint('[Audio] 睡眠定时（播完本章）触发，停止播放');
        cancelSleepTimer();
        _shouldAutoAdvance = false;
        await pause();
        return;
      }

      final SentenceQueueAction action = _queue.onSentenceCompleted(epoch);
      switch (action) {
        case PlaySentenceAction(:final int epoch):
          debugPrint('[Audio] 触发下一段播放: 章$_chapterIndex 段$_currentIndex');
          await _playCurrent(epoch);
        case LoadNextChapterAction():
          debugPrint('[Audio] 本章朗读结束，自动续播下一章');
          await _advanceToNextChapter();
        case ReachedBookEndAction():
          await _players.stopKeepAlive();
          debugPrint('[Audio] 全书朗读结束: 共 ${_book?.chapters.length ?? 0} 章');
        case StopOnTooManyFailuresAction():
          await _players.stopKeepAlive();
          break;
        case IgnoreStaleEpochAction():
          break;
      }
    } catch (e, stack) {
      debugPrint('[Audio] 连播异常，已捕获: $e');
      debugPrint('[Audio] 堆栈: $stack');
      if (_isCurrentEpoch(epoch)) _shouldAutoAdvance = false;
    } finally {
      if (_completingEpoch == epoch) _completingEpoch = null;
    }
  }

  Future<void> _advanceToNextChapter() async {
    final Book? book = _book;
    final Future<List<String>> Function(Book, int)? loader = _chapterLoader;
    if (book == null || loader == null) {
      debugPrint('[Audio] 未注入章节加载器，无法续播下一章');
      _shouldAutoAdvance = false;
      return;
    }

    final int newEpoch = _queue.bumpEpoch();
    _cancelPrefetch();

    int next = _chapterIndex + 1;
    while (next < book.chapters.length) {
      List<String> sentences = const <String>[];
      try {
        sentences = await loader(book, next);
      } catch (e) {
        debugPrint('[Audio] 章节$next 加载失败，跳过: $e');
      }
      final SentenceQueueAction action = _queue.resolveChapterCandidate(
        candidateChapterIndex: next,
        candidateSentenceCount: sentences.length,
        epoch: newEpoch,
      );
      switch (action) {
        case IgnoreStaleEpochAction():
          return;
        case LoadNextChapterAction(:final int nextChapterIndex):
          if (sentences.isEmpty) {
            debugPrint('[Audio] 章节$next 无有效正文，跳过');
          }
          next = nextChapterIndex;
          continue;
        case ReachedBookEndAction():
          debugPrint('[Audio] 全书朗读结束（共 ${book.chapters.length} 章）');
          return;
        case PlaySentenceAction():
          _sentences = SentenceUnit.fromList(sentences);
          _wavCache.clearMemory();
          chapterIndexNotifier.value = next;
          _publishSentenceIndex();

          _updateQueue(next);
          _wavCache.purgeOtherChapters(
            book.id,
            next,
            protectedChapters: _cacheManager.protectedChaptersOf(book.id),
            isStillValid: () => _isCurrentEpoch(newEpoch),
          );
          _resetCacheState();
          await _playCurrent(newEpoch);
          if (!_isCurrentEpoch(newEpoch)) return;
          await saveProgress();
          debugPrint('[Audio] 已自动进入下一章: 章$next 共 ${_sentences.length} 句');
          return;
        case StopOnTooManyFailuresAction():
          return;
      }
    }

    debugPrint('[Audio] 全书朗读结束（共 ${book.chapters.length} 章）');
    _shouldAutoAdvance = false;
  }

  Future<void> _playCurrent(int epoch) async {
    if (!_isCurrentEpoch(epoch)) return;
    if (!_isTtsAvailable) {
      debugPrint('[Audio] TTS 未初始化，跳过播放');
      lastErrorNotifier.value = '语音引擎未就绪，请检查设置页模型状态';
      return;
    }

    while (_isCurrentEpoch(epoch)) {
      if (_currentIndex < 0 || _currentIndex >= _sentences.length) return;

      // 只要处于播放队列，全程保持后台静音保活运行，切段不停止。
      unawaited(_players.startKeepAlive());

      final int playingIndex = _currentIndex;
      try {
        final Stopwatch switchSw = Stopwatch()..start();
        bool cacheHit = false;
        int synthMs = 0;

        // 检查双播放器 Ping-Pong 是否已提前加载好本句。
        final bool switched = await _players.trySwitchToPreloaded(
          chapterIndex: _chapterIndex,
          sentenceIndex: playingIndex,
          isEpochValid: () => _isCurrentEpoch(epoch),
        );
        if (!_isCurrentEpoch(epoch)) return;
        if (switched) {
          _queue.onSentenceSucceeded(epoch);
          await _activateAndPlay(epoch, playingIndex);
          switchSw.stop();
          debugPrint(
            '[Perf] 段#$playingIndex | 缓存命中: true (Ping-Pong) | '
            '合成耗时: 0ms | 切段起播耗时: ${switchSw.elapsedMilliseconds}ms',
          );
          return;
        }

        _players.clearPreload();
        cacheHit =
            await _wavCache.getCachedPath(_chapterIndex, playingIndex) != null;
        if (!_isCurrentEpoch(epoch)) return;

        // 在线 OpenAI 兼容接口支持边合成边返回 MP3。当前句未命中缓存时
        // 直接把响应流交给 just_audio，避免等待整段音频落盘后才开始播放。
        final bool canStream = _apiConfig.isApiMode &&
            _apiConfig.provider == TtsApiProvider.openai &&
            !cacheHit;
        if (canStream) {
          bool streamStarted = false;
          try {
            _wavCache.cancelInFlight();
            _onlineTts.cancelInFlight();
            final OnlineStreamAudioSource source = OnlineStreamAudioSource(
              openStream: () => _onlineTts.openAudioStream(
                text: _sentences[playingIndex].spokenText,
                config: _apiConfig,
              ),
            );
            _shouldAutoAdvance = false;
            await _players.setAudioSource(source);
            if (!_isCurrentEpoch(epoch)) return;
            streamStarted = true;
          } on TtsCancelledException {
            rethrow;
          } catch (e) {
            // 流式失败时回退到原有落盘合成，避免把起播问题变成跳句。
            _onlineTts.cancelInFlight();
            debugPrint('[Audio] 句$playingIndex 流式起播失败，回退落盘: $e');
          }
          if (streamStarted) {
            _queue.onSentenceSucceeded(epoch);
            lastErrorNotifier.value = null;
            await _activateAndPlay(epoch, playingIndex, streaming: true);
            switchSw.stop();
            debugPrint(
              '[Perf] 句#$playingIndex | 流式起播 | '
              '切句起播耗时: ${switchSw.elapsedMilliseconds}ms',
            );
            return;
          }
        }

        final Stopwatch synthSw = Stopwatch()..start();
        final String path = await _wavCache.ensureWav(
          chapterIndex: _chapterIndex,
          index: playingIndex,
          isStillValid: () => _isCurrentEpoch(epoch),
          synthesize: () => _synthesize(playingIndex),
        );
        synthSw.stop();
        synthMs = cacheHit ? 0 : synthSw.elapsedMilliseconds;
        if (!_isCurrentEpoch(epoch)) return;
        if (!await File(path).exists()) {
          throw StateError('WAV 文件不存在: $path');
        }

        if (!_isCurrentEpoch(epoch)) return;

        // 切源前重置状态，避免 just_audio / Windows 在 completed 后切源卡死。
        _shouldAutoAdvance = false;
        await _players.setFilePath(path);
        if (!_isCurrentEpoch(epoch)) return;
        _queue.onSentenceSucceeded(epoch);
        lastErrorNotifier.value = null;
        await _activateAndPlay(epoch, playingIndex);
        switchSw.stop();
        debugPrint(
          '[Perf] 句#$playingIndex | 缓存命中: $cacheHit | '
          '合成耗时: ${synthMs}ms | 切句起播耗时: ${switchSw.elapsedMilliseconds}ms',
        );
        return;
      } on TtsCancelledException {
        debugPrint('[Audio] 当前段合成被抢占，终止本次播放 epoch=$epoch');
        return;
      } catch (e) {
        if (!_isCurrentEpoch(epoch)) return;
        debugPrint('[Audio] 段$_currentIndex 合成/播放失败，跳过: $e');
        lastErrorNotifier.value = '合成/播放失败: $e';
        _wavCache.removeKey(_chapterIndex, playingIndex);

        final SentenceQueueAction action = _queue.onSentenceFailed(epoch);
        switch (action) {
          case IgnoreStaleEpochAction():
            return;
          case StopOnTooManyFailuresAction(:final int consecutiveFailures):
            await _players.stopKeepAlive();
            debugPrint('[Audio] 连续 $consecutiveFailures 段失败，停止播放');
            return;
          case LoadNextChapterAction():
            await _advanceToNextChapter();
            return;
          case ReachedBookEndAction():
            await _players.stopKeepAlive();
            debugPrint('[Audio] 全书朗读结束');
            return;
          case PlaySentenceAction():
            _publishSentenceIndex();
        }
      }
    }
  }

  Future<void> _activateAndPlay(
    int epoch,
    int playingIndex, {
    bool streaming = false,
  }) async {
    // Windows WinRT MediaPlayer 切源后会重置 PlaybackRate 为 1.0。
    await _players.syncSpeedIfNeeded(speedNotifier.value);
    if (!_isCurrentEpoch(epoch)) return;
    _shouldAutoAdvance = _canAdvanceFrom(_currentIndex);
    _publishSentenceIndex();
    if (!streaming || !_apiConfig.isApiMode) {
      unawaited(_prefetchAhead(epoch));
    }
    _isPreviewSource = false;
    previewAudioNotifier.value = false;
    _players.play();
    if (!streaming || !_apiConfig.isApiMode) {
      unawaited(_preloadNextSentence(epoch, _chapterIndex, playingIndex + 1));
    }
  }

  Future<void> _preloadNextSentence(
    int epoch,
    int chapterIndex,
    int nextIndex,
  ) async {
    if (nextIndex < 0 ||
        nextIndex >= _sentences.length ||
        !_isCurrentEpoch(epoch)) {
      return;
    }
    await _players.preloadNext(
      chapterIndex: chapterIndex,
      nextIndex: nextIndex,
      speed: speedNotifier.value,
      isEpochValid: () => _isCurrentEpoch(epoch),
      synthesizePath: () => _wavCache.ensureWav(
        chapterIndex: chapterIndex,
        index: nextIndex,
        isStillValid: () => _isCurrentEpoch(epoch),
        synthesize: () => _synthesize(nextIndex),
      ),
    );
  }

  void _cancelPrefetch() {
    _players.clearPreload();
    _wavCache.cancelInFlight();
    _tts.cancelPending();
    _onlineTts.cancelInFlight();
    debugPrint('[Audio] 预合成队列已抢占 epoch=$_epoch');
  }

  bool _isCurrentEpoch(int epoch) => epoch == _epoch;

  Future<void> _prefetchAhead(int epoch) async {
    _isForegroundPrefetching = true;
    try {
      final int chapter = _chapterIndex;
      final bool isApi = _apiConfig.isApiMode;
      await _wavCache.prefetchAhead(
        currentIndex: _currentIndex,
        total: _sentences.length,
        chapterIndex: chapter,
        isStillValid: () => _isCurrentEpoch(epoch),
        synthesizeIndex: _synthesize,
        sentenceLength: (int idx) => _sentences[idx].spokenText.runes.length,
        basePrefetchWindow: isApi ? 3 : null,
        minCharBuffer: isApi ? 450 : 200,
        maxPrefetchWindow: 12,
        sequential: isApi,
      );
    } finally {
      _isForegroundPrefetching = false;
    }
  }

  Future<String> _synthesize(int index) async {
    final Book? book = _book;
    if (book == null) throw StateError('[Audio] 未加载书籍');
    return _synthesizeText(
      text: _sentences[index].spokenText,
      bookId: book.id,
      chapterIndex: _chapterIndex,
      sentenceIndex: index,
    );
  }

  int _effectiveSpeakerId(int? overrideSpeakerId) {
    if (_apiConfig.isMatchaMode) return 0;
    final int raw = overrideSpeakerId ?? _speakerId;
    final int maxSid = _tts.numSpeakers > 0 ? _tts.numSpeakers - 1 : 173;
    return raw.clamp(0, maxSid);
  }

  String get _effectiveEngineType => 'matcha';

  AudioCacheProfile get _cacheProfile => _tts.cacheProfile(
        speakerId: _effectiveSpeakerId(_speakerId),
        speed: 1.0,
        denoise: _denoiseLevel,
        engineType: _effectiveEngineType,
      );

  Future<String> _synthesizeText({
    required String text,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    int? speakerId,
    bool highPriority = true,
  }) async {
    if (_apiConfig.isApiMode) {
      final Stopwatch sw = Stopwatch()..start();
      final String path = await _onlineTts.synthesizeToFile(
        text: text,
        config: _apiConfig,
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: sentenceIndex,
      );
      sw.stop();
      _recordPerfSample(text.runes.length, sw.elapsedMilliseconds);
      return path;
    }
    return _tts.synthesizeToWav(
      request: TtsRequest(
        text: text,
        speakerId: _effectiveSpeakerId(speakerId),
        speed: 1.0,
        denoiseLevel: _denoiseLevel,
        engineType: _effectiveEngineType,
      ),
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
      highPriority: highPriority,
    );
  }

  Future<void> onSentenceFinished([int? expectedEpoch]) async {
    final Book? book = _book;
    if (book == null) return;
    final int epoch = expectedEpoch ?? _epoch;
    await _wavCache.pruneAfterSentence(
      bookId: book.id,
      chapterIndex: _chapterIndex,
      currentIndex: _currentIndex,
      protectChapterDiskCache:
          _cacheManager.isChapterProtected(book.id, _chapterIndex),
      isStillValid: () => _isCurrentEpoch(epoch),
    );
  }

  // ============================================================
  // 整章缓存、试听、定时与资源释放
  // ============================================================

  Future<void> toggleChapterCache() async {
    if (_cacheManager.notifier.value.isCaching) {
      stopChapterCache();
    } else {
      await startChapterCache();
    }
  }

  void stopChapterCache() => _cacheManager.stop();

  Future<void> startChapterCache() async {
    final Book? book = _book;
    if (!_isTtsAvailable || book == null || _sentences.isEmpty) return;

    final int targetChapter = _chapterIndex;
    final int targetSpeaker = _speakerId;
    await AudioChapterCacheHelper.startChapterCache(
      cacheManager: _cacheManager,
      wavCache: _wavCache,
      bookId: book.id,
      targetChapter: targetChapter,
      sentences: _sentences,
      isForegroundBusy: () => _isForegroundPrefetching || _wavCache.hasInFlight,
      isStillValid: () =>
          _book?.id == book.id &&
          _chapterIndex == targetChapter &&
          _speakerId == targetSpeaker,
      synthesize: (int i, String spokenText) => _synthesizeText(
        text: spokenText,
        bookId: book.id,
        chapterIndex: targetChapter,
        sentenceIndex: i,
        speakerId: targetSpeaker,
        highPriority: false,
      ),
    );
  }

  void _resetCacheState() {
    _cacheManager.reset(_sentences.length);
    unawaited(_syncDiskCacheProgress());
  }

  Future<void> _syncDiskCacheProgress() async {
    final Book? book = _book;
    if (book == null || _sentences.isEmpty || _apiConfig.isApiMode) return;

    final int targetChapter = _chapterIndex;
    final int targetSpeaker = _speakerId;
    await AudioChapterCacheHelper.syncDiskCacheProgress(
      cacheManager: _cacheManager,
      wavCache: _wavCache,
      bookId: book.id,
      targetChapter: targetChapter,
      sentences: _sentences,
      profile: _cacheProfile,
      isStillValid: () =>
          _book?.id == book.id &&
          _chapterIndex == targetChapter &&
          _speakerId == targetSpeaker,
    );
  }

  Future<void> playPreview(String text) async {
    if (!_isTtsAvailable) {
      throw StateError('[Audio] TTS 未初始化或在线 API 未配置，无法试听');
    }
    final int epoch = _queue.bumpEpoch();
    _cancelPrefetch();

    if (_apiConfig.isApiMode && _apiConfig.provider == TtsApiProvider.openai) {
      bool streamStarted = false;
      try {
        final OnlineStreamAudioSource source = OnlineStreamAudioSource(
          openStream: () => _onlineTts.openAudioStream(
            text: text,
            config: _apiConfig,
          ),
        );
        _shouldAutoAdvance = false;
        await _players.setAudioSource(source);
        if (!_isCurrentEpoch(epoch)) return;
        streamStarted = true;
      } on TtsCancelledException {
        rethrow;
      } catch (e) {
        _onlineTts.cancelInFlight();
        debugPrint('[Audio] 试听流式起播失败，回退落盘: $e');
      }
      if (streamStarted) {
        _isPreviewSource = true;
        readingAudioNotifier.value = false;
        _players.play();
        debugPrint('[Audio] 试听流式播放已开始');
        return;
      }
    }

    final String path = await _synthesizeText(
      text: text,
      bookId: '_preview',
      chapterIndex: 0,
      sentenceIndex: 0,
    );
    if (!_isCurrentEpoch(epoch)) return;

    _shouldAutoAdvance = false;
    await _players.setFilePath(path);
    if (!_isCurrentEpoch(epoch)) return;
    _isPreviewSource = true;
    readingAudioNotifier.value = false;
    _players.play();
    debugPrint('[Audio] 试听播放已开始');
  }

  void _publishSentenceIndex() {
    currentSentenceIndexNotifier.value = _currentIndex;
    playbackState.add(playbackState.value.copyWith(queueIndex: _currentIndex));
  }

  bool get _hasNextChapter {
    final Book? book = _book;
    return book != null && _chapterIndex + 1 < book.chapters.length;
  }

  bool _canAdvanceFrom(int index) =>
      index < _sentences.length - 1 || _hasNextChapter;

  void _updateQueue(int chapterIndex) {
    final Book? book = _book;
    if (book == null) return;

    final List<MediaItem> items = AudioPerfTracker.buildMediaQueue(
      book: book,
      chapterIndex: chapterIndex,
      sentences: _sentences,
    );

    queue.add(items);
    if (items.isNotEmpty && _currentIndex < items.length) {
      mediaItem.add(items[_currentIndex]);
    }
  }

  PlaybackProgress currentProgress() {
    return _progressCoordinator.buildSnapshot(
      bookId: _book?.id ?? '',
      chapterIndex: _chapterIndex,
      sentenceIndex: _currentIndex,
      speed: speedNotifier.value,
      speakerId: _speakerId,
    );
  }

  Future<void> saveProgress() => _progressCoordinator.save(currentProgress());

  void setSleepTimerMinutes(int minutes) => _sleepTimer.setMinutes(minutes);
  void setSleepAfterChapter() => _sleepTimer.setAfterChapter();
  void cancelSleepTimer() => _sleepTimer.cancel();

  Future<void> disposeResources() async {
    _queue.bumpEpoch();
    _sleepTimer.dispose();
    _cacheManager.dispose();
    _cancelPrefetch();

    await _players.dispose();
    await _tts.dispose();
    _onlineTts.dispose();

    currentSentenceIndexNotifier.dispose();
    chapterIndexNotifier.dispose();
    speedNotifier.dispose();
    playingNotifier.dispose();
    readingAudioNotifier.dispose();
    previewAudioNotifier.dispose();
    activeBookNotifier.dispose();
    perfStatsNotifier.dispose();
    lastErrorNotifier.dispose();

    _wavCache.clearMemory();
    debugPrint('[Audio] 资源已释放');
  }
}
