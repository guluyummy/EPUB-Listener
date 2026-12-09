import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../models/book.dart';
import '../../models/chapter_block.dart';
import '../../models/playback_progress.dart';
import '../../services/audio_handler.dart';
import 'settings_page.dart';
import '../widgets/player_controls.dart';
import '../widgets/reader_blocks_view.dart';
import '../widgets/sentence_list_view.dart';

/// 听书播放页：句子高亮滚动、点句跳转、断点持久化、播控。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.appState,
    required this.book,
    this.resume,
    this.stopOnDispose = false,
  });

  final AppState appState;
  final Book book;
  final PlaybackProgress? resume;
  final bool stopOnDispose;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late int _chapterIndex;

  /// 当前句的本地**镜像**，唯一真相源在 [BookAudioHandler]。
  ///
  /// 只用于「把播放上下文交给 handler」时传起始句，不参与持久化 ——
  /// 早期这里被当成持久化来源，章内自动连播时它不更新，退出页面时
  /// 会把 handler 已经存好的正确断点覆盖回旧值。
  late int _sentenceIndex;

  List<String> _sentences = const <String>[];
  List<ChapterBlock> _blocks = const <ChapterBlock>[];

  bool _loading = true;

  /// 自动朗读是否已经排过一次，防止重复触发。
  bool _autoStartScheduled = false;

  /// 点击「回到当前」按钮时递增，通知正文视图立刻滚动到高亮段落/句。
  final ValueNotifier<int> _locateTrigger = ValueNotifier<int>(0);

  AppState get _app => widget.appState;
  BookAudioHandler get _handler => _app.audioHandler;

  @override
  void initState() {
    super.initState();
    _chapterIndex = _clampChapter(widget.resume?.chapterIndex ?? 0);
    _sentenceIndex = widget.resume?.sentenceIndex ?? 0;
    // 自动连播进入下一章时，由 Handler 通知 UI 同步标题与正文列表。
    _handler.chapterIndexNotifier.addListener(_onHandlerChapterChanged);
    // 章内逐句推进时同步本地镜像（build 不依赖它，无需 setState）。
    _handler.currentSentenceIndexNotifier
        .addListener(_onHandlerSentenceChanged);
    _handler.lastErrorNotifier.addListener(_onHandlerErrorChanged);
    _loadChapter();
  }

  /// Handler 推进到下一句：只同步镜像，不动 UI（高亮由列表自己监听同一 notifier）。
  void _onHandlerSentenceChanged() {
    final int index = _handler.currentSentenceIndexNotifier.value;
    if (index != _sentenceIndex) _sentenceIndex = index;
  }

  void _onHandlerErrorChanged() {
    if (!mounted) return;
    final String? err = _handler.lastErrorNotifier.value;
    if (err == null || err.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err), duration: const Duration(seconds: 5)),
    );
  }

  /// Handler 自动续播到下一章：只重载展示数据。
  ///
  /// 这里**不能**再调用 handler.switchChapter —— 连播已经在新章节上跑起来了，
  /// 重复下发会递增 epoch 把刚合成好的音频全部作废，出现「刚进下一章就卡住」。
  Future<void> _onHandlerChapterChanged() async {
    final int index = _handler.chapterIndexNotifier.value;
    if (!mounted || index == _chapterIndex) return;
    try {
      final List<ChapterBlock> blocks = await _app.loadChapterBlocks(
        book: widget.book,
        chapterIndex: index,
      );
      // 加载期间用户可能已再次切章，值变了就丢弃这次结果。
      if (!mounted || index != _handler.chapterIndexNotifier.value) return;
      setState(() {
        _chapterIndex = index;
        _blocks = blocks;
        _sentences = _flatten(blocks);
        _sentenceIndex = _handler.currentSentenceIndex;
      });
    } catch (e) {
      debugPrint('[Player] 自动切章重载失败: $e');
    }
  }

  List<String> _flatten(List<ChapterBlock> blocks) =>
      blocks.expand((ChapterBlock b) => b.sentences).toList(growable: false);

  int _clampChapter(int index) {
    if (widget.book.chapters.isEmpty) return 0;
    return index.clamp(0, widget.book.chapters.length - 1);
  }

  Future<void> _loadChapter() async {
    setState(() => _loading = true);
    try {
      final List<ChapterBlock> blocks = await _app.loadChapterBlocks(
        book: widget.book,
        chapterIndex: _chapterIndex,
      );
      if (!mounted) return;
      final List<String> sentences = _flatten(blocks);
      _blocks = blocks;
      _sentences = sentences;
      _sentenceIndex = _sentenceIndex.clamp(
        0,
        sentences.isEmpty ? 0 : sentences.length - 1,
      );
      // 首屏即高亮当前进度句（即使尚未开始朗读或模型未就绪）。
      _handler.currentSentenceIndexNotifier.value = _sentenceIndex;
    } catch (e) {
      debugPrint('[Player] 章节加载失败: $e');
      _sentences = const <String>[];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    _scheduleAutoStart();
  }

  /// 首次加载完成后只触发一次自动朗读。
  ///
  /// 绝不能在 build() 里注册 postFrameCallback —— 那会每帧排入一个新回调，
  /// 使 loadBook 被无限重复调用（TTS 无限合成、MediaItem 无限重建、内存暴涨）。
  void _scheduleAutoStart() {
    if (_autoStartScheduled || !mounted) return;
    if (_sentences.isEmpty || !_app.ttsReady) return;
    _autoStartScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startPlayback();
    });
  }

  /// 加载完成或点句跳转后，把播放上下文交给 AudioHandler。
  Future<void> _startPlayback() async {
    if (_sentences.isEmpty || !_app.ttsReady) return;
    // 若从迷你播放条重新展开当前正在播放/暂停的同一章，保留既有播放状态不打断。
    if (_handler.activeBook?.id == widget.book.id &&
        _handler.currentChapterIndex == _chapterIndex &&
        _handler.sentenceCount == _sentences.length) {
      _sentenceIndex = _handler.currentSentenceIndex;
      _handler.currentSentenceIndexNotifier.value = _sentenceIndex;
      return;
    }
    await _handler.loadBook(
      book: widget.book,
      sentences: _sentences,
      chapterIndex: _chapterIndex,
      sentenceIndex: _sentenceIndex,
      resume: widget.resume,
    );
    await _handler.saveProgress();
  }

  /// 点句跳转：交给 handler（它负责发布高亮索引并落盘断点）。
  ///
  /// 不要在这里直接写 `currentSentenceIndexNotifier` —— 那是 handler 的状态，
  /// 由 `jumpToSentence` 统一发布，页面重复写会造成双重通知。
  Future<void> _onSentenceTap(int index) async {
    _sentenceIndex = index;
    await _handler.jumpToSentence(index);
    await _handler.saveProgress();
  }

  Future<void> _switchChapter(int chapterIndex) async {
    if (chapterIndex == _chapterIndex) return;
    setState(() {
      _chapterIndex = chapterIndex;
      _sentenceIndex = 0;
    });
    await _loadChapter();
    if (!mounted || _sentences.isEmpty) return;
    await _handler.switchChapter(
      chapterIndex: chapterIndex,
      sentences: _sentences,
      sentenceIndex: 0,
    );
    await _handler.saveProgress();
  }

  void _showChapterSheet() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('章节目录',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface)),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.book.chapters.length,
                itemBuilder: (BuildContext itemContext, int index) {
                  final bool active = index == _chapterIndex;
                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: ListTile(
                      shape: const StadiumBorder(),
                      tileColor: active ? scheme.secondaryContainer : null,
                      title: Text(
                        widget.book.chapters[index].title,
                        style: TextStyle(
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.normal,
                          color: active
                              ? scheme.onSecondaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                      trailing: active
                          ? Icon(Icons.check, color: scheme.primary)
                          : null,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        unawaited(_switchChapter(index));
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _handler.chapterIndexNotifier.removeListener(_onHandlerChapterChanged);
    _handler.currentSentenceIndexNotifier
        .removeListener(_onHandlerSentenceChanged);
    _handler.lastErrorNotifier.removeListener(_onHandlerErrorChanged);
    _locateTrigger.dispose();
    // 断点一律由 handler 自己落盘（它持有唯一真相源：书、章、句、语速、音色）。
    // 页面只用本地镜像去「设置起始句」，绝不参与持久化，
    // 否则章内自动连播后退出会覆盖成进入页面时那一句。
    unawaited(_handler.saveProgress());
    if (widget.stopOnDispose) {
      unawaited(_handler.stop());
    }
    // 资源由 AppState 统一释放，不在此处 dispose handler。
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String chapterTitle = widget.book.chapters.isEmpty
        ? '无章节'
        : widget.book.chapters[_chapterIndex].title;

    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(widget.book.title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            Text(chapterTitle, style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: <Widget>[
          ListenableBuilder(
            listenable: _app,
            builder: (BuildContext context, Widget? _) => IconButton(
              onPressed: () => _app.setReaderMode(!_app.readerMode),
              icon: Icon(
                _app.readerMode
                    ? Icons.format_list_numbered
                    : Icons.article_outlined,
              ),
              tooltip: _app.readerMode ? '切换到单句模式' : '切换到整篇阅读',
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(child: _buildBody()),
          if (_sentences.isNotEmpty)
            PlayerControls(
              handler: _handler,
              speakerCount: _app.tts.numSpeakers,
              speakerNames: _app.tts.speakerNames,
              onShowChapters: _showChapterSheet,
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_sentences.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.description_outlined, size: 56),
              const SizedBox(height: 16),
              const Text('本章没有可朗读的文本'),
              const SizedBox(height: 16),
              if (!_app.ttsReady)
                FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext context) =>
                          SettingsPage(appState: _app),
                    ),
                  ),
                  child: const Text('去配置模型'),
                )
              else
                FilledButton(
                  onPressed: _startPlayback,
                  child: const Text('开始朗读'),
                ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            if (!_app.ttsReady) _buildModelWarning(),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListenableBuilder(
                    listenable: _app,
                    builder: (BuildContext context, Widget? _) => _app
                                .readerMode &&
                            _blocks.isNotEmpty
                        ? ReaderBlocksView(
                            blocks: _blocks,
                            currentIndex: _handler.currentSentenceIndexNotifier,
                            onTap: _onSentenceTap,
                            fontSize: _app.fontSize,
                            locateTrigger: _locateTrigger,
                          )
                        : SentenceListView(
                            sentences: _sentences,
                            currentIndex: _handler.currentSentenceIndexNotifier,
                            onTap: _onSentenceTap,
                            fontSize: _app.fontSize,
                            locateTrigger: _locateTrigger,
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: _app,
          builder: (BuildContext context, Widget? _) {
            if (!_app.showPerfOverlay) return const SizedBox.shrink();
            return Positioned(
              top: 12,
              right: 12,
              child: _buildPerfOverlay(),
            );
          },
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: _buildLocateHighlightButton(),
        ),
      ],
    );
  }

  Future<void> _jumpBackToHighlight() async {
    if (_handler.activeBook?.id == widget.book.id &&
        _handler.currentChapterIndex != _chapterIndex) {
      await _onHandlerChapterChanged();
    }
    if (!mounted) return;
    _locateTrigger.value++;
  }

  /// 右下角悬浮按钮：立刻滚回当前听书高亮段落/句子。
  Widget _buildLocateHighlightButton() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer.withValues(alpha: 0.94),
      elevation: 3,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _jumpBackToHighlight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.my_location_rounded,
                size: 18,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 6),
              Text(
                '回到当前',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 实时合成速率浮窗（显示 token/s 与最近一次合成耗时）。
  Widget _buildPerfOverlay() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TtsPerfStats?>(
      valueListenable: _handler.perfStatsNotifier,
      builder: (BuildContext context, TtsPerfStats? stats, Widget? _) {
        final String ep = _app.tts.epLabel;
        final String epSuffix = ep.isNotEmpty ? ' · $ep' : '';
        final String memSuffix = (stats != null && stats.memoryMb > 0)
            ? ' · ${stats.memoryMb}MB'
            : '';
        final String label = stats == null
            ? '等待合成…'
            : '${stats.tokensPerSec.toStringAsFixed(1)} 字/s · ${stats.durationMs}ms$epSuffix$memSuffix';
        return Material(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.92),
          elevation: 3,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.bolt, size: 16, color: scheme.primary),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _app.setShowPerfOverlay(false),
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 模型未就绪时的顶部提示条（避免用户以为是 App 卡住）。
  Widget _buildModelWarning() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: <Widget>[
            Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '模型未就绪，无法朗读',
                style: TextStyle(fontSize: 13, color: scheme.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      SettingsPage(appState: _app),
                ),
              ),
              child: const Text('去设置'),
            ),
          ],
        ),
      ),
    );
  }
}
