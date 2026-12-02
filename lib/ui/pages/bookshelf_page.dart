import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../models/book.dart';
import '../../models/playback_progress.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cards.dart';
import '../widgets/mini_player_bar.dart';
import '../widgets/rainbow_flow_effect.dart';
import 'player_page.dart';
import 'settings_page.dart';

/// 书架页：M3 响应式自适应（窄屏单列列表 + FAB；宽屏 2~4 列封面网格）。
class BookshelfPage extends StatefulWidget {
  const BookshelfPage({
    super.key,
    required this.appState,
    this.showSettingsAction = true,
  });

  final AppState appState;
  final bool showSettingsAction;

  @override
  State<BookshelfPage> createState() => BookshelfPageState();
}

class BookshelfPageState extends State<BookshelfPage> {
  static const double _wideBreakpoint = 600.0;

  /// 每本书的断点进度（用于展示真实进度条，避免无 value 的无限重绘）。
  final Map<String, PlaybackProgress> _progress = <String, PlaybackProgress>{};

  /// 缓存每本书的文件是否存在，避免在卡片 build() 内做同步磁盘 IO。
  final Map<String, bool> _fileExists = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _loadBookMeta();
  }

  Future<void> _loadBookMeta() async {
    final Map<String, PlaybackProgress> loaded = <String, PlaybackProgress>{};
    final Map<String, bool> existsMap = <String, bool>{};
    for (final Book book in widget.appState.books) {
      final PlaybackProgress? progress =
          await widget.appState.storage.getProgress(book.id);
      if (progress != null) loaded[book.id] = progress;
      existsMap[book.id] = await File(book.filePath).exists();
    }
    if (!mounted) return;
    setState(() {
      _progress
        ..clear()
        ..addAll(loaded);
      _fileExists
        ..clear()
        ..addAll(existsMap);
    });
  }

  /// 供外部（如退出图书返回书架时）刷新进度条与文件状态。
  Future<void> refreshBookMeta() => _loadBookMeta();

  /// 供外部（如桌面端 NavigationRail 顶部按钮）触发导入书籍。
  Future<void> importBook() => _importEpub();

  Future<void> _importEpub() async {
    try {
      debugPrint('[Bookshelf] 开始选择文件...');
      final List<PlatformFile> picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>[
          'epub',
          'txt',
          'mobi',
          'azw',
          'azw3',
          'docx',
          'rtf',
          'html',
          'htm',
          'mhtml',
          'mht',
        ],
      );

      debugPrint('[Bookshelf] 文件选择器返回: ${picked.length} 个文件');
      if (picked.isEmpty) {
        debugPrint('[Bookshelf] 用户取消选择');
        return;
      }

      final PlatformFile file = picked.first;
      debugPrint('[Bookshelf] 选中文件: ${file.name}, 路径: ${file.path}');

      final Book? book = await _importPickedFile(file);
      if (!mounted || book == null) {
        debugPrint('[Bookshelf] 导入返回 null 或页面已卸载');
        return;
      }

      await _loadBookMeta();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('已导入《${book.title}》，共 ${book.chapters.length} 章')),
      );
    } catch (e, stackTrace) {
      debugPrint('[Bookshelf] 导入失败: $e');
      debugPrint('[Bookshelf] 堆栈: $stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('导入失败: $e'),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  /// 双通道导入：优先本地路径直拷，失败或无路径时退回字节流落盘。
  Future<Book?> _importPickedFile(PlatformFile file) async {
    final String? path = file.path;
    if (path != null && File(path).existsSync()) {
      try {
        return await widget.appState.importEpub(path);
      } catch (e) {
        debugPrint('[Bookshelf] 路径直拷失败，回退字节流: $e');
      }
    } else {
      debugPrint('[Bookshelf] 无可用本地路径，走字节流导入: ${file.name}');
    }

    return widget.appState.importEpubStream(
      fileName: file.name,
      byteStream: file.readAsByteStream(),
    );
  }

  Future<void> _openBook(
    Book book, {
    PlaybackProgress? resumeOverride,
  }) async {
    final PlaybackProgress? progress =
        resumeOverride ?? await widget.appState.storage.getProgress(book.id);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PlayerPage(
          appState: widget.appState,
          book: book,
          resume: progress,
          stopOnDispose: false,
        ),
      ),
    );
    // 返回书架后刷新进度展示。
    if (mounted) await _loadBookMeta();
  }

  (Book?, PlaybackProgress?) _findMostRecentPlayback() {
    Book? bestBook;
    PlaybackProgress? bestProgress;
    for (final Book book in widget.appState.books) {
      final PlaybackProgress? p = _progress[book.id];
      if (p == null) continue;
      if (bestProgress == null ||
          (p.updatedAt ?? 0) > (bestProgress.updatedAt ?? 0)) {
        bestBook = book;
        bestProgress = p;
      }
    }
    return (bestBook, bestProgress);
  }

  Future<void> _deleteBook(Book book) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('删除书籍'),
        content: Text('确定要从书架移除《${book.title}》吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.appState.removeBook(book.id);
      if (mounted) {
        setState(() {
          _progress.remove(book.id);
          _fileExists.remove(book.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final (Book? recentBook, PlaybackProgress? recentProgress) =
        _findMostRecentPlayback();

    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              SliverAppBar.large(
                title: const Text('我的书架'),
                actions: widget.showSettingsAction
                    ? <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (BuildContext context) =>
                                  SettingsPage(appState: widget.appState),
                            ),
                          ),
                          icon: const Icon(Icons.settings_outlined),
                          tooltip: '设置',
                        ),
                      ]
                    : null,
              ),
              _buildBody(scheme, isWide),
              // 底部占位空间，避免内容被 Mini Player 遮挡
              const SliverToBoxAdapter(
                child: SizedBox(height: 88),
              ),
            ],
          ),
          // Mini Player 悬浮在底部
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: MiniPlayerBar(
              appState: widget.appState,
              recentBook: recentBook,
              recentProgress: recentProgress,
              onOpenPlayer: (Book book, PlaybackProgress? resume) =>
                  _openBook(book, resumeOverride: resume),
            ),
          ),
        ],
      ),
      floatingActionButton: isWide
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 80), // 避免与 MiniPlayer 重叠
              child: maybeRainbowBorder(
                context,
                FloatingActionButton.extended(
                  onPressed: _importEpub,
                  icon: const Icon(Icons.add),
                  label: const Text('导入书籍'),
                  backgroundColor: Theme.of(context)
                              .extension<AppThemeExtension>()
                              ?.isRainbow ??
                          false
                      ? AppThemeExtension.neutralControlFill
                      : null,
                  foregroundColor: Theme.of(context)
                              .extension<AppThemeExtension>()
                              ?.isRainbow ??
                          false
                      ? AppThemeExtension.neutralControlForeground
                      : null,
                ),
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                glowOpacity: AppThemeExtension.rainbowFlowGlowEmphasized,
              ),
            ),
    );
  }

  Widget _buildBody(ColorScheme scheme, bool isWide) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.appState,
        widget.appState.audioHandler.activeBookNotifier,
      ]),
      builder: (BuildContext context, Widget? _) {
        final String? activeBookId =
            widget.appState.audioHandler.activeBookNotifier.value?.id;
        if (widget.appState.loading && widget.appState.books.isEmpty) {
          return const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (widget.appState.books.isEmpty) {
          return SliverFillRemaining(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.menu_book, size: 72, color: scheme.primary),
                    const SizedBox(height: 16),
                    Text(
                      '书架还是空的',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.appState.ttsReady
                          ? '点击「导入书籍」，支持 EPUB / TXT / MOBI / DOCX / RTF / HTML。'
                          : '点击「导入书籍」，支持 EPUB / TXT / MOBI / DOCX / RTF / HTML。\n语音模型未就绪，请到设置页检查。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    if (isWide) ...<Widget>[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _importEpub,
                        icon: const Icon(Icons.add),
                        label: const Text('导入书籍'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        if (isWide) {
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.68,
              ),
              delegate: SliverChildBuilderDelegate(
                (BuildContext context, int index) {
                  final Book book = widget.appState.books[index];
                  return BookGridCard(
                    book: book,
                    exists: _fileExists[book.id] ?? true,
                    progress: _progress[book.id],
                    isActive: book.id == activeBookId,
                    onTap: () => _openBook(book),
                    onDelete: () => _deleteBook(book),
                  );
                },
                childCount: widget.appState.books.length,
              ),
            ),
          );
        }

        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
          sliver: SliverList.builder(
            itemCount: widget.appState.books.length,
            itemBuilder: (BuildContext context, int index) {
              final Book book = widget.appState.books[index];
              return BookListCard(
                book: book,
                exists: _fileExists[book.id] ?? true,
                progress: _progress[book.id],
                isActive: book.id == activeBookId,
                onTap: () => _openBook(book),
                onDelete: () => _deleteBook(book),
              );
            },
          ),
        );
      },
    );
  }
}
