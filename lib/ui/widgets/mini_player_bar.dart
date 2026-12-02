import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../models/book.dart';
import '../../models/playback_progress.dart';
import '../../services/audio_handler.dart';
import '../theme/app_theme.dart';
import 'book_cover.dart';
import 'rainbow_flow_effect.dart';

/// 书架底部悬浮迷你播放条（Mini Player）：
/// - 有当前/最近播放书籍时展示书名、章节进度与播放/暂停按钮；
/// - 无播放记录时自动隐藏；
/// - 点击卡片展开全屏播放页。
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.appState,
    required this.recentBook,
    required this.recentProgress,
    required this.onOpenPlayer,
  });

  final AppState appState;
  final Book? recentBook;
  final PlaybackProgress? recentProgress;
  final void Function(Book book, PlaybackProgress? resume) onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final BookAudioHandler handler = appState.audioHandler;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        handler.activeBookNotifier,
        handler.chapterIndexNotifier,
        handler.currentSentenceIndexNotifier,
        handler.playingNotifier,
      ]),
      builder: (BuildContext context, Widget? _) {
        final Book? active = handler.activeBookNotifier.value;
        final Book? targetBook = active ?? recentBook;
        if (targetBook == null) {
          return const SizedBox.shrink();
        }

        final bool isCurrentActive = active?.id == targetBook.id;
        final int totalChapters = targetBook.chapters.length;
        final int chapterIdx = isCurrentActive
            ? handler.chapterIndexNotifier.value
            : (recentProgress?.chapterIndex ?? 0);
        final int safeChapterIdx =
            totalChapters > 0 ? chapterIdx.clamp(0, totalChapters - 1) : 0;
        final int sentenceIdx = isCurrentActive
            ? handler.currentSentenceIndexNotifier.value
            : (recentProgress?.sentenceIndex ?? 0);
        final bool isPlaying = isCurrentActive && handler.playingNotifier.value;

        final String chapterProgressText = totalChapters > 0
            ? '第 ${safeChapterIdx + 1}/$totalChapters 章 · 第 ${sentenceIdx + 1} 句'
            : '第 ${sentenceIdx + 1} 句';
        final PlaybackProgress? openResume =
            isCurrentActive ? handler.currentProgress() : recentProgress;

        final ColorScheme scheme = Theme.of(context).colorScheme;
        final bool rainbowTheme =
            Theme.of(context).extension<AppThemeExtension>()?.isRainbow ?? false;

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: maybeRainbowBorder(
            context,
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Material(
                  elevation: 2,
                  color: rainbowTheme
                      ? AppThemeExtension.neutralControlFill.withValues(alpha: 0.95)
                      : scheme.secondaryContainer.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpenPlayer(targetBook, openResume),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          BookCover(
                            filePath: targetBook.filePath,
                            title: targetBook.title,
                            width: 40,
                            height: 48,
                            borderRadius: 6,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  targetBook.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  chapterProgressText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: scheme.onSecondaryContainer
                                        .withValues(alpha: 0.85),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: scheme.primary,
                              foregroundColor: scheme.onPrimary,
                            ),
                            onPressed: () {
                              if (isCurrentActive) {
                                handler.togglePlayPause();
                              } else {
                                onOpenPlayer(targetBook, openResume);
                              }
                            },
                            tooltip: isPlaying ? '暂停' : '播放',
                            icon: Icon(
                              isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
        );
      },
    );
  }
}
