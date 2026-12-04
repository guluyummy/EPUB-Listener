import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../models/book.dart';
import '../../models/playback_progress.dart';
import '../../services/audio_handler.dart';
import '../../widgets/google_ai_glow_container.dart';
import '../theme/app_theme.dart';
import 'book_cover.dart';

/// 书架底部悬浮迷你播放条（Mini Player）：
/// - 有当前/最近播放书籍时展示书名、章节进度与右侧 40dp 播放/暂停圆形按钮；
/// - 无播放记录时自动隐藏；
/// - 外框采用 Google AI Mode「局部流星弧段 + 双层内向模糊」边框：
///   平时静态 1px `#2C3230` 边框，实际朗读发声时触发流星弧段与内透微光，
///   内部以略小 2px 的 `#181C1B` 实心卡片遮罩中心区域。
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
        handler.readingAudioNotifier,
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

        final ThemeData theme = Theme.of(context);
        final ColorScheme scheme = theme.colorScheme;
        final bool isDark = theme.brightness == Brightness.dark;
        final bool rainbowTheme =
            theme.extension<AppThemeExtension>()?.isRainbow ?? false;

        final Color backgroundColor =
            isDark ? scheme.surfaceContainer : scheme.secondaryContainer;
        final Color titleColor =
            isDark ? scheme.onSurface : scheme.onSecondaryContainer;
        final Color subtitleColor = isDark
            ? scheme.onSurfaceVariant
            : scheme.onSecondaryContainer.withValues(alpha: 0.82);
        final Color playButtonBg = scheme.primaryContainer;
        final Color playButtonFg = scheme.onPrimaryContainer;

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: GoogleAiGlowContainer(
            isActive: rainbowTheme && isPlaying,
            borderRadius: 18.0,
            backgroundColor: backgroundColor,
            child: Material(
              type: MaterialType.transparency,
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
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              chapterProgressText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: subtitleColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: Material(
                          color: playButtonBg,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            iconSize: 22,
                            color: playButtonFg,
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
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
