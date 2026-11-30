import 'package:material_ui/material_ui.dart';

import 'formula_text.dart';

/// 正文句子列表：ListView.builder 懒加载 + 当前朗读句高亮 + 精准自动滚动。
///
/// 遵守规范：长列表必须用 builder，不一次性渲染整章 Text；
/// 监听 ValueNotifier 实现高亮与滚动，UI 与业务解耦。
class SentenceListView extends StatefulWidget {
  const SentenceListView({
    super.key,
    required this.sentences,
    required this.currentIndex,
    required this.onTap,
    this.fontSize = 17.0,
  });

  final List<String> sentences;
  final ValueNotifier<int> currentIndex;
  final ValueChanged<int> onTap;
  final double fontSize;

  @override
  State<SentenceListView> createState() => _SentenceListViewState();
}

class _SentenceListViewState extends State<SentenceListView> {
  static const int _keyWindowRadius = 30;

  late final ScrollController _scrollController;
  final Map<int, GlobalKey> _itemKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    widget.currentIndex.addListener(_onIndexChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scrollToIndexCentered(widget.currentIndex.value, animate: false);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SentenceListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentences != widget.sentences ||
        oldWidget.currentIndex != widget.currentIndex) {
      if (oldWidget.currentIndex != widget.currentIndex) {
        oldWidget.currentIndex.removeListener(_onIndexChanged);
        widget.currentIndex.addListener(_onIndexChanged);
      }
      _itemKeys.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scrollToIndexCentered(widget.currentIndex.value, animate: false);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.currentIndex.removeListener(_onIndexChanged);
    _itemKeys.clear();
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey? _keyFor(int index) {
    // 仅给当前朗读句前后窗口内的条目分配 GlobalKey，防止长章滑动时 Key 无界累积。
    if ((index - widget.currentIndex.value).abs() > _keyWindowRadius) {
      return null;
    }
    return _itemKeys.putIfAbsent(index, () => GlobalKey());
  }

  void _pruneDistantKeys(int center) {
    _itemKeys.removeWhere(
      (int k, GlobalKey _) => (k - center).abs() > _keyWindowRadius,
    );
  }

  void _onIndexChanged() {
    _scrollToIndexCentered(widget.currentIndex.value, animate: true);
  }

  /// 将目标高亮句精准滚动到屏幕正中央（alignment: 0.50）。
  ///
  /// 若目标项距离当前视口较远尚未挂载，则根据已挂载项估算偏移并多帧逼近，
  /// 保证重新进入图书或远距离跳转时也能稳稳落在屏幕正中。
  void _scrollToIndexCentered(
    int index, {
    required bool animate,
    int attempt = 0,
  }) {
    if (index < 0 || index >= widget.sentences.length) return;
    _pruneDistantKeys(index);
    if (!_scrollController.hasClients) return;

    final BuildContext? ctx = _itemKeys[index]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.50,
        duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
        curve: Curves.easeOut,
      );
      return;
    }

    if (attempt >= 5) return;

    final double maxScroll = _scrollController.position.maxScrollExtent;
    double targetOffset = index * (widget.fontSize * 4.8);
    if (attempt > 0 && _itemKeys.isNotEmpty) {
      // 根据当前已挂载项的索引位置做比例微调，快速逼近目标句。
      int? nearestIdx;
      for (final MapEntry<int, GlobalKey> e in _itemKeys.entries) {
        if (e.value.currentContext == null) continue;
        if (nearestIdx == null ||
            (e.key - index).abs() < (nearestIdx - index).abs()) {
          nearestIdx = e.key;
        }
      }
      if (nearestIdx != null) {
        final double stepPx = widget.fontSize * 4.8;
        targetOffset = _scrollController.offset + (index - nearestIdx) * stepPx;
      }
    }

    _scrollController.jumpTo(targetOffset.clamp(0.0, maxScroll));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToIndexCentered(index, animate: animate, attempt: attempt + 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double verticalPad =
            (constraints.maxHeight * 0.45).clamp(24.0, 420.0);
        return ValueListenableBuilder<int>(
          valueListenable: widget.currentIndex,
          builder: (BuildContext context, int activeIndex, Widget? _) {
            return ListView.builder(
              controller: _scrollController,
              padding:
                  EdgeInsets.symmetric(horizontal: 20, vertical: verticalPad),
              itemCount: widget.sentences.length,
              itemBuilder: (BuildContext context, int index) {
                final bool isActive = index == activeIndex;
                return Padding(
                  key: _keyFor(index),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Material(
                    color: isActive
                        ? scheme.secondaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: isActive
                            ? scheme.primary
                            : scheme.surfaceContainerHighest,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isActive
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      title: FormulaText(
                        widget.sentences[index],
                        style: TextStyle(
                          fontSize: widget.fontSize,
                          height: 1.8,
                          color: isActive
                              ? scheme.onSecondaryContainer
                              : scheme.onSurface,
                          fontWeight:
                              isActive ? FontWeight.w500 : FontWeight.normal,
                        ),
                      ),
                      onTap: () => widget.onTap(index),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
