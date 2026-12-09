import 'package:flutter/foundation.dart';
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
    this.locateTrigger,
  });

  final List<String> sentences;
  final ValueNotifier<int> currentIndex;
  final ValueChanged<int> onTap;
  final double fontSize;
  final ValueListenable<int>? locateTrigger;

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
    widget.locateTrigger?.addListener(_onLocateRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scrollToIndexCentered(widget.currentIndex.value, animate: false);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SentenceListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locateTrigger != widget.locateTrigger) {
      oldWidget.locateTrigger?.removeListener(_onLocateRequested);
      widget.locateTrigger?.addListener(_onLocateRequested);
    }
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
    widget.locateTrigger?.removeListener(_onLocateRequested);
    _itemKeys.clear();
    _scrollController.dispose();
    super.dispose();
  }

  void _onLocateRequested() {
    if (!mounted) return;
    _scrollToIndexCentered(widget.currentIndex.value, animate: true);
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
        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: verticalPad),
          itemCount: widget.sentences.length,
          itemBuilder: (BuildContext context, int index) {
            return _SentenceItem(
              key: _keyFor(index),
              index: index,
              text: widget.sentences[index],
              fontSize: widget.fontSize,
              currentIndex: widget.currentIndex,
              scheme: scheme,
              onTap: () => widget.onTap(index),
            );
          },
        );
      },
    );
  }
}

/// 单条句子组件：仅当自身的「是否当前朗读句」状态翻转时才局部 rebuild，
/// 避免切句时整张 ListView 与全部可见条目重绘。
class _SentenceItem extends StatefulWidget {
  const _SentenceItem({
    super.key,
    required this.index,
    required this.text,
    required this.fontSize,
    required this.currentIndex,
    required this.scheme,
    required this.onTap,
  });

  final int index;
  final String text;
  final double fontSize;
  final ValueNotifier<int> currentIndex;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  State<_SentenceItem> createState() => _SentenceItemState();
}

class _SentenceItemState extends State<_SentenceItem> {
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    _isActive = widget.currentIndex.value == widget.index;
    widget.currentIndex.addListener(_onIndexChanged);
  }

  @override
  void didUpdateWidget(covariant _SentenceItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      oldWidget.currentIndex.removeListener(_onIndexChanged);
      widget.currentIndex.addListener(_onIndexChanged);
    }
    _isActive = widget.currentIndex.value == widget.index;
  }

  @override
  void dispose() {
    widget.currentIndex.removeListener(_onIndexChanged);
    super.dispose();
  }

  void _onIndexChanged() {
    final bool next = widget.currentIndex.value == widget.index;
    if (next != _isActive && mounted) {
      setState(() => _isActive = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = widget.scheme;
    final bool isActive = _isActive;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: isActive ? scheme.secondaryContainer : Colors.transparent,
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
            backgroundColor:
                isActive ? scheme.primary : scheme.surfaceContainerHighest,
            child: Text(
              '${widget.index + 1}',
              style: TextStyle(
                fontSize: 11,
                color: isActive ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
          ),
          title: FormulaText(
            widget.text,
            style: TextStyle(
              fontSize: widget.fontSize,
              height: 1.8,
              color: isActive ? scheme.onSecondaryContainer : scheme.onSurface,
              fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
            ),
          ),
          onTap: widget.onTap,
        ),
      ),
    );
  }
}
