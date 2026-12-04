import 'package:material_ui/material_ui.dart';

import '../../models/book.dart';
import '../../models/playback_progress.dart';
import 'book_cover.dart';

double _calcProgress(Book book, PlaybackProgress? progress) {
  final int total = book.chapters.length;
  if (progress == null || total == 0) return 0.0;
  return ((progress.chapterIndex + 1) / total).clamp(0.0, 1.0);
}

Color _invalidBookColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFD68077)
      : const Color(0xFFB3534A);
}

String _formatAuthorSubtitle(
    Book book, bool exists, PlaybackProgress? current) {
  if (!exists) return '文件已失效，请重新导入';
  final String author = book.author.isEmpty ? '未知作者' : book.author;
  final int total = book.chapters.length;
  return current == null
      ? '$author · $total 章'
      : '$author · 第 ${current.chapterIndex + 1}/$total 章';
}

class _BookMenuButton extends StatelessWidget {
  const _BookMenuButton({required this.onDelete});

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: Icon(Icons.more_vert, size: 20, color: scheme.onSurfaceVariant),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onSelected: (String value) {
        if (value == 'delete') onDelete();
      },
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'delete',
          child: Row(
            children: <Widget>[
              Icon(Icons.delete_outline, size: 18),
              SizedBox(width: 8),
              Text('删除书籍'),
            ],
          ),
        ),
      ],
    );
  }
}

/// 桌面端 / 平板端网格书籍卡片（竖向封面 + 标题/作者/进度条/操作菜单）。
class BookGridCard extends StatelessWidget {
  const BookGridCard({
    super.key,
    required this.book,
    required this.exists,
    required this.onTap,
    required this.onDelete,
    this.progress,
    this.isActive = false,
  });

  final Book book;
  final bool exists;
  final PlaybackProgress? progress;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double ratio = _calcProgress(book, progress);
    final int pct = (ratio * 100).round();
    final Color titleColor =
        isActive ? scheme.onSecondaryContainer : scheme.onSurface;
    final Color subColor = isActive
        ? scheme.onSecondaryContainer.withValues(alpha: 0.78)
        : scheme.onSurfaceVariant;

    final Color cardColor =
        isActive ? scheme.secondaryContainer : scheme.surfaceContainer;
    final Widget card = Card.filled(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cardColor,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: exists ? onTap : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: BookCover(
                  filePath: book.filePath,
                  title: book.title,
                  borderRadius: 12,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: titleColor,
                          ),
                        ),
                      ),
                      _BookMenuButton(onDelete: onDelete),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      exists
                          ? (book.author.isEmpty ? '未知作者' : book.author)
                          : '文件已失效，请重新导入',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: exists ? subColor : _invalidBookColor(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(4),
                            backgroundColor: Theme.of(context)
                                    .progressIndicatorTheme
                                    .linearTrackColor ??
                                scheme.surfaceContainerHighest,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Theme.of(context).progressIndicatorTheme.color ??
                                  scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          exists ? (progress == null ? '未读' : '$pct%') : '失效',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: subColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return card;
  }
}

/// 手机端紧凑单列书籍卡片（左侧竖向封面缩略图 + 右侧信息与进度条）。
class BookListCard extends StatelessWidget {
  const BookListCard({
    super.key,
    required this.book,
    required this.exists,
    required this.onTap,
    required this.onDelete,
    this.progress,
    this.isActive = false,
  });

  final Book book;
  final bool exists;
  final PlaybackProgress? progress;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double ratio = _calcProgress(book, progress);
    final int pct = (ratio * 100).round();
    final String subtitle = _formatAuthorSubtitle(book, exists, progress);
    final Color titleColor =
        isActive ? scheme.onSecondaryContainer : scheme.onSurface;
    final Color subColor = isActive
        ? scheme.onSecondaryContainer.withValues(alpha: 0.78)
        : scheme.onSurfaceVariant;

    final Color cardColor =
        isActive ? scheme.secondaryContainer : scheme.surfaceContainer;
    final Widget card = Card.filled(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cardColor,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: exists ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: <Widget>[
              BookCover(
                filePath: book.filePath,
                title: book.title,
                width: 56,
                height: 76,
                borderRadius: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: titleColor,
                            ),
                          ),
                        ),
                        _BookMenuButton(onDelete: onDelete),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: exists ? subColor : _invalidBookColor(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: LinearProgressIndicator(
                              value: ratio,
                              minHeight: 4,
                              borderRadius: BorderRadius.circular(4),
                              backgroundColor: Theme.of(context)
                                      .progressIndicatorTheme
                                      .linearTrackColor ??
                                  scheme.surfaceContainerHighest,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context)
                                        .progressIndicatorTheme
                                        .color ??
                                    scheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            progress == null ? '未读' : '$pct%',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: subColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: card,
    );
  }
}
