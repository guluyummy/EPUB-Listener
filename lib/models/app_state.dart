import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/audio_handler.dart';
import '../services/bundled_model_service.dart';
import '../services/epub_service.dart';
import '../services/storage_service.dart';
import '../services/tts_isolate_service.dart';
import '../utils/online_text_chunker.dart';
import '../utils/text_util.dart';
import '../utils/wav_util.dart';
import 'book.dart';
import 'chapter_block.dart';
import 'engine_selection.dart';
import 'tts_api_config.dart';

/// 全局应用状态（轻量 ChangeNotifier，无 Provider 依赖）。
///
/// 持有：书架列表、TTS 服务、EPUB 服务、AudioHandler、当前模型配置。
/// UI 通过 AnimatedBuilder/ListenableBuilder 订阅。
class AppState extends ChangeNotifier {
  AppState({
    required StorageService storage,
    required EpubService epub,
    required TtsIsolateService tts,
    required BookAudioHandler audioHandler,
  })  : _storage = storage,
        _epub = epub,
        _tts = tts,
        _audioHandler = audioHandler;

  final StorageService _storage;
  final EpubService _epub;
  final TtsIsolateService _tts;
  final BookAudioHandler _audioHandler;

  List<Book> _books = const <Book>[];
  EngineSelection _engine = const EngineSelection();
  bool _loading = false;
  String? _error;

  /// 启动流程是否已跑完（跑完之前 UI 显示准备页）。
  bool _initialized = false;

  /// 启动阶段文案，供准备页展示进度（如「准备内置语音模型 120/364」）。
  String _bootStage = '正在启动…';

  /// 当前主题配色方案索引。
  int _themeColorIndex = 0;

  /// CPU 推理线程数（2~4）。
  int _numThreads = KokoroModelConfig.defaultNumThreads;

  /// 音频去噪处理档位。
  AudioDenoiseLevel _denoiseLevel = AudioDenoiseLevel.light;

  /// 是否显示实时合成速率浮窗（字/秒）。
  bool _showPerfOverlay = false;

  /// 是否使用整篇阅读视图（true：整篇排版，false：单句列表）。
  bool _readerMode = true;

  /// 播放页正文字号（14~26）。
  double _fontSize = 17.0;

  /// 外接在线 TTS API 配置。
  TtsApiConfig _apiConfig = const TtsApiConfig();

  List<Book> get books => List<Book>.unmodifiable(_books);
  EngineSelection get engineSelection => _engine;
  String? get modelDir => _engine.activeDir;
  bool get localTtsReady => _engine.ttsReady;
  bool get ttsReady =>
      _apiConfig.isApiMode ? _apiConfig.isApiReady : _engine.ttsReady;
  bool get loading => _loading;
  String? get error => _error;
  bool get initialized => _initialized;
  String get bootStage => _bootStage;
  int get themeColorIndex => _themeColorIndex;
  int get numThreads => _numThreads;
  AudioDenoiseLevel get denoiseLevel => _denoiseLevel;
  bool get showPerfOverlay => _showPerfOverlay;
  bool get readerMode => _readerMode;
  double get fontSize => _fontSize;
  TtsApiConfig get apiConfig => _apiConfig;
  TtsIsolateService get tts => _tts;
  BookAudioHandler get audioHandler => _audioHandler;
  StorageService get storage => _storage;

  void _setBootStage(String stage) {
    if (_bootStage == stage) return;
    _bootStage = stage;
    notifyListeners();
  }

  /// 应用启动：加载书架与模型目录，若模型就绪则初始化 TTS。
  ///
  /// 模型来源优先级：
  /// 1. 已配置且文件齐全的外部/私有目录（用户手动指定过的）；
  /// 2. APK 内置模型（首次启动自动落地到私有目录，约 192MB，只需一次）。
  ///
  /// **必须在 runApp 之后调用**：首次启动要搬运 192MB 模型，放在首帧之前
  /// 会让界面长时间白屏（真机上表现为「App 打不开」）。
  Future<void> initialize() async {
    _setLoading(true);
    try {
      _setBootStage('读取书架…');
      // 并行读取本地持久化配置，缩短冷启动阻塞时间。
      final (
        List<Book> loadedBooks,
        String? savedModelDir,
        int themeIdx,
        int threads,
        int denoiseIdx,
        bool showPerf,
        bool readerMode,
        double fontSize,
        TtsApiConfig apiConfig,
      ) = await (
        _storage.loadBooks(),
        _storage.getModelDir(),
        _storage.getThemeColorIndex(),
        _storage.getNumThreads(),
        _storage.getDenoiseLevelIndex(),
        _storage.getShowPerfOverlay(),
        _storage.getReaderMode(),
        _storage.getFontSize(),
        _storage.getTtsApiConfig(),
      ).wait;
      _books = loadedBooks;
      _themeColorIndex = themeIdx;
      _numThreads = threads;
      _denoiseLevel = AudioDenoiseLevel.values[denoiseIdx];
      _audioHandler.setDenoiseLevel(_denoiseLevel);
      _showPerfOverlay = showPerf;
      _readerMode = readerMode;
      _fontSize = fontSize;
      _apiConfig = apiConfig;
      _audioHandler.updateApiConfig(_apiConfig);
      debugPrint('[AppState] 书架 ${_books.length} 本, 模型目录 $savedModelDir');

      final String? matchaDir =
          await BundledModelService.installMatchaIfBundled(
        onProgress: (int done, int total) =>
            _setBootStage('准备内置 Matcha 模型 $done/$total'),
      );

      final String? validCustomDir = (savedModelDir != null &&
              savedModelDir.isNotEmpty &&
              KokoroModelConfig.isMatchaReady(savedModelDir))
          ? savedModelDir
          : null;
      _engine = EngineSelection(
        mode: _apiConfig.mode,
        customDir: validCustomDir,
        matchaDir:
            (matchaDir != null && KokoroModelConfig.isMatchaReady(matchaDir))
                ? matchaDir
                : null,
      );

      final String? initialDir = _engine.activeDir;
      if (initialDir != null && initialDir.isNotEmpty) {
        _setBootStage('加载语音引擎…');
        await setupModel(initialDir);
      }
      // 过期缓存清理放到后台异步执行，不再阻塞首屏进入书架。
      unawaited(
        TtsIsolateService.cleanStaleCache().catchError((Object e) {
          debugPrint('[AppState] 后台清理过期缓存失败（忽略）: $e');
          return 0;
        }),
      );
      _error = null;
    } catch (e) {
      _error = e.toString();
      debugPrint('[AppState] 初始化失败: $e');
    } finally {
      _initialized = true;
      _setBootStage('就绪');
      _setLoading(false);
    }
  }

  /// 设置并初始化模型目录。
  Future<void> setupModel(String dir) async {
    try {
      final KokoroModelConfig? config = _engine.buildConfig(
        numThreads: _numThreads,
        overrideDir: dir,
      );
      if (config == null) {
        _engine = _engine.copyWith(ttsReady: false);
        _error = '模型目录为空';
        notifyListeners();
        return;
      }
      final List<String> missing = config.missingFiles();
      if (missing.isNotEmpty) {
        _engine = _engine.copyWith(ttsReady: false);
        _error = '模型文件缺失: ${missing.join(", ")}';
        notifyListeners();
        return;
      }

      await _tts.initialize(config);
      await _storage.setModelDir(dir);
      _engine = _engine.copyWith(customDir: dir, ttsReady: true);
      _error = null;
      debugPrint('[AppState] 模型初始化成功 (${config.engineType}): $dir');
    } catch (e) {
      _engine = _engine.copyWith(ttsReady: false);
      _error = '模型初始化失败: $e';
      debugPrint('[AppState] $error');
    }
    notifyListeners();
  }

  /// 导入 EPUB（外部 URI → App 私有目录 → 解析章节目录）。
  Future<Book?> importEpub(String sourcePath) =>
      _importAndRegister(() => _storage.importEpub(sourcePath));

  /// 无本地路径场景导入（Android content:// 等）：
  /// 直接按字节流写入 App 私有目录，再解析章节目录。
  Future<Book?> importEpubStream({
    required String fileName,
    required Stream<List<int>> byteStream,
  }) =>
      _importAndRegister(
        () => _storage.importEpubStream(
          fileName: fileName,
          byteStream: byteStream,
        ),
      );

  /// 统一的「落地 → 解析 → 入库」流程，避免两条导入路径各写一套逻辑。
  Future<Book?> _importAndRegister(Future<Book> Function() staging) async {
    _setLoading(true);
    try {
      final Book imported = await staging();
      final Book parsed = await _epub.parseBook(imported.filePath);
      final Book complete = Book(
        id: imported.id,
        filePath: imported.filePath,
        title: parsed.title,
        author: parsed.author,
        chapters: parsed.chapters,
        importedAt: imported.importedAt,
      );

      // 重复导入同一本书时覆盖旧条目，而不是在书架上堆出两行。
      _books = <Book>[
        ..._books.where((Book b) => b.id != complete.id),
        complete,
      ];
      await _storage.saveBooks(_books);
      _error = null;
      debugPrint('[AppState] 导入完成: ${complete.title}');
      notifyListeners();
      return complete;
    } catch (e) {
      _error = '导入失败: $e';
      debugPrint('[AppState] $error');
      notifyListeners();
      return null;
    } finally {
      _setLoading(false);
    }
  }

  static const int _maxCachedChapters = 6;
  final Map<String, List<ChapterBlock>> _chapterBlocksCache =
      <String, List<ChapterBlock>>{};

  /// 读取章节排版块（渲染层使用）。
  ///
  /// - 屏幕始终按自然段落（[ChapterBlock]）展示，绝不跨段合并或打碎段落；
  /// - 在线模式下仅在段内调用 [OnlineTextChunker.rechunkForOnline] 细化服务端朗读分片，
  ///   将首句延迟压缩 2 倍以上，同时避免自回归模型长句早停；
  /// - 内置 6 章内存 LRU 缓存，消除切章时 AudioHandler 与 PlayerPage 重复解析同一 EPUB。
  Future<List<ChapterBlock>> loadChapterBlocks({
    required Book book,
    required int chapterIndex,
  }) async {
    if (chapterIndex < 0 || chapterIndex >= book.chapters.length) {
      return const <ChapterBlock>[];
    }
    final String cacheKey =
        '${book.id}_${chapterIndex}_${_apiConfig.isApiMode ? "api" : "local"}';
    final List<ChapterBlock>? cached = _chapterBlocksCache.remove(cacheKey);
    if (cached != null) {
      _chapterBlocksCache[cacheKey] = cached;
      return cached;
    }

    final List<ChapterBlock> raw = await _epub.readChapterBlocks(
      filePath: book.filePath,
      chapter: book.chapters[chapterIndex],
    );
    final List<ChapterBlock> blocks = <ChapterBlock>[];
    for (final ChapterBlock block in raw) {
      // 二次兜底：过滤不可朗读句，保持渲染块与 TTS 索引严格一致。
      final List<String> sentences = TextUtil.filterReadable(block.sentences);
      if (sentences.isNotEmpty) {
        blocks.add(ChapterBlock(sentences: sentences));
      }
    }

    final List<ChapterBlock> finalBlocks = _apiConfig.isApiMode
        ? OnlineTextChunker.rechunkForOnline(blocks)
        : blocks;

    _chapterBlocksCache[cacheKey] = finalBlocks;
    while (_chapterBlocksCache.length > _maxCachedChapters) {
      _chapterBlocksCache.remove(_chapterBlocksCache.keys.first);
    }
    return finalBlocks;
  }

  Future<List<String>> loadChapterSentences({
    required Book book,
    required int chapterIndex,
  }) async {
    final List<ChapterBlock> blocks = await loadChapterBlocks(
      book: book,
      chapterIndex: chapterIndex,
    );
    return blocks
        .expand((ChapterBlock b) => b.sentences)
        .toList(growable: false);
  }

  /// 删除书籍。
  Future<void> removeBook(String bookId) async {
    await audioHandler.clearBookIfActive(bookId);
    await _storage.removeBook(bookId);
    _chapterBlocksCache.removeWhere(
      (String key, List<ChapterBlock> _) => key.startsWith('${bookId}_'),
    );
    _books = _books.where((Book b) => b.id != bookId).toList();
    notifyListeners();
  }

  /// 切换 Material 3 主题配色方案并持久化保存。
  Future<void> setThemeColorIndex(int index) async {
    if (_themeColorIndex == index) return;
    _themeColorIndex = index;
    notifyListeners();
    await _storage.setThemeColorIndex(index);
  }

  /// 调整 CPU 推理线程数（2~8），若引擎已就绪则自动重载生效。
  Future<void> setNumThreads(int threads) async {
    final int clamped = threads.clamp(2, 8);
    if (_numThreads == clamped) return;
    _numThreads = clamped;
    notifyListeners();
    await _storage.setNumThreads(clamped);
    final KokoroModelConfig? config = _engine.buildConfig(numThreads: clamped);
    if (config != null && config.missingFiles().isEmpty) {
      await setupModel(config.modelDir);
    }
  }

  /// 调整音频去噪处理档位并持久化，新合成的句子立即生效。
  Future<void> setDenoiseLevel(AudioDenoiseLevel level) async {
    if (_denoiseLevel == level) return;
    _denoiseLevel = level;
    _audioHandler.setDenoiseLevel(level);
    notifyListeners();
    await _storage.setDenoiseLevelIndex(level.index);
  }

  /// 开关播放页实时合成速率浮窗并持久化。
  Future<void> setShowPerfOverlay(bool show) async {
    if (_showPerfOverlay == show) return;
    _showPerfOverlay = show;
    notifyListeners();
    await _storage.setShowPerfOverlay(show);
  }

  /// 切换整篇阅读视图 / 单句模式并持久化。
  Future<void> setReaderMode(bool readerMode) async {
    if (_readerMode == readerMode) return;
    _readerMode = readerMode;
    notifyListeners();
    await _storage.setReaderMode(readerMode);
  }

  /// 调整播放页正文字号并持久化。
  Future<void> setFontSize(double size) async {
    final double clamped = size.clamp(14.0, 26.0);
    if (_fontSize == clamped) return;
    _fontSize = clamped;
    notifyListeners();
    await _storage.setFontSize(clamped);
  }

  /// 更新朗读引擎模式或在线 API 配置并持久化（本地引擎切换时自动重载 Isolate）。
  Future<void> updateApiConfig(TtsApiConfig config) async {
    final TtsEngineMode prevMode = _apiConfig.mode;

    _apiConfig = config;
    _engine = _engine.copyWith(mode: config.mode);
    _audioHandler.updateApiConfig(config);
    notifyListeners();
    await _storage.setTtsApiConfig(config);

    final String? targetDir = _engine.activeDir;
    if (prevMode != config.mode &&
        !config.isApiMode &&
        targetDir != null &&
        targetDir.isNotEmpty) {
      await setupModel(targetDir);
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _loading = value;
    notifyListeners();
  }

  /// 释放资源（App 退出时由 EpubListenerApp 生命周期显式调用，避免重复释放）。
  Future<void> disposeResources() async {
    await _audioHandler.disposeResources();
    // 注意：_audioHandler.disposeResources() 内部已调用 _tts.dispose()，
    // 这里不再重复 dispose，防止原生指针二次释放。
  }
}
