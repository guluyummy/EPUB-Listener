import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/chapter_block.dart';
import 'formula_text.dart';

/// 阅读视图：按「排版块」渲染正文，与朗读句子队列解耦。
///
/// - 渲染层只消费 [ChapterBlock.displayText]，公式交给 [FormulaText]；
/// - 朗读层仍按句子索引推进，这里只负责把「当前句所在的段落」高亮并滚入视野；
/// - 点击段落跳到该段第一句，保持两种视图的进度同步。
class ReaderBlocksView extends StatefulWidget {
  const ReaderBlocksView({
    super.key,
    required this.blocks,
    required this.currentIndex,
    required this.onTap,
    this.fontSize = 17.0,
    this.locateTrigger,
  });

  final List<ChapterBlock> blocks;
  final ValueNotifier<int> currentIndex;
  final ValueChanged<int> onTap;
  final double fontSize;
  final ValueListenable<int>? locateTrigger;

  @override
  State<ReaderBlocksView> createState() => _ReaderBlocksViewState();
}

class _ReaderBlocksViewState extends State<ReaderBlocksView> {
  static const int _keyWindowRadius = 12;

  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _blockKeys = <int, GlobalKey>{};
  final ValueNotifier<int> _activeBlockNotifier = ValueNotifier<int>(-1);
  late List<int> _blockStarts;

  @override
  void initState() {
    super.initState();
    _rebuildIndex();
    _activeBlockNotifier.value = _activeBlock(widget.currentIndex.value);
    widget.currentIndex.addListener(_onIndexChanged);
    widget.locateTrigger?.addListener(_onLocateRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToActive(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant ReaderBlocksView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locateTrigger != widget.locateTrigger) {
      oldWidget.locateTrigger?.removeListener(_onLocateRequested);
      widget.locateTrigger?.addListener(_onLocateRequested);
    }
    if (oldWidget.blocks != widget.blocks ||
        oldWidget.currentIndex != widget.currentIndex) {
      if (oldWidget.currentIndex != widget.currentIndex) {
        oldWidget.currentIndex.removeListener(_onIndexChanged);
        widget.currentIndex.addListener(_onIndexChanged);
      }
      _rebuildIndex();
      _activeBlockNotifier.value = _activeBlock(widget.currentIndex.value);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToActive(animate: false);
      });
    }
  }

  @override
  void dispose() {
    widget.currentIndex.removeListener(_onIndexChanged);
    widget.locateTrigger?.removeListener(_onLocateRequested);
    _activeBlockNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onLocateRequested() {
    if (!mounted) return;
    _activeBlockNotifier.value = _activeBlock(widget.currentIndex.value);
    _scrollToActive(animate: true);
  }

  void _rebuildIndex() {
    _blockKeys.clear();
    _blockStarts = <int>[];
    int start = 0;
    for (final ChapterBlock block in widget.blocks) {
      _blockStarts.add(start);
      start += block.sentences.length;
    }
  }

  int _activeBlock(int sentenceIndex) {
    if (_blockStarts.isEmpty) return -1;
    int lo = 0;
    int hi = _blockStarts.length - 1;
    while (lo <= hi) {
      final int mid = (lo + hi) >> 1;
      if (_blockStarts[mid] <= sentenceIndex) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return hi.clamp(0, _blockStarts.length - 1);
  }

  void _onIndexChanged() {
    final int nextBlock = _activeBlock(widget.currentIndex.value);
    if (nextBlock == _activeBlockNotifier.value) return;
    _activeBlockNotifier.value = nextBlock;
    _scrollToActive(animate: true);
  }

  void _scrollToActive({required bool animate, int attempt = 0}) {
    final int active = _activeBlock(widget.currentIndex.value);
    if (active < 0) return;
    _blockKeys.removeWhere(
      (int k, GlobalKey _) => (k - active).abs() > _keyWindowRadius,
    );
    if (!_scrollController.hasClients) return;

    final BuildContext? ctx = _blockKeys[active]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.50,
        duration: animate ? const Duration(milliseconds: 280) : Duration.zero,
        curve: Curves.easeOut,
      );
      return;
    }

    if (attempt >= 6 || widget.blocks.isEmpty) return;

    final double maxScroll = _scrollController.position.maxScrollExtent;
    final double ratio = active / widget.blocks.length;
    double targetOffset =
        maxScroll > 0 ? ratio * maxScroll : active * (widget.fontSize * 6.0);
    if (attempt > 0 && _blockKeys.isNotEmpty) {
      int? nearestIdx;
      for (final MapEntry<int, GlobalKey> e in _blockKeys.entries) {
        if (e.value.currentContext == null) continue;
        if (nearestIdx == null ||
            (e.key - active).abs() < (nearestIdx - active).abs()) {
          nearestIdx = e.key;
        }
      }
      if (nearestIdx != null) {
        final double stepPx = widget.fontSize * 6.0;
        targetOffset =
            _scrollController.offset + (active - nearestIdx) * stepPx;
      }
    }

    _scrollController.jumpTo(targetOffset.clamp(0.0, maxScroll));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToActive(animate: animate, attempt: attempt + 1);
    });
  }

  GlobalKey? _keyFor(int index) {
    final int active = _activeBlock(widget.currentIndex.value);
    if (active >= 0 && (index - active).abs() > _keyWindowRadius) return null;
    return _blockKeys.putIfAbsent(index, () => GlobalKey());
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double verticalPad =
            (constraints.maxHeight * 0.42).clamp(24.0, 380.0);
        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(20, verticalPad, 20, verticalPad),
          itemCount: widget.blocks.length,
          itemBuilder: (BuildContext context, int index) {
            return _ReaderBlockItem(
              key: _keyFor(index),
              index: index,
              displayText: widget.blocks[index].displayText,
              fontSize: widget.fontSize,
              activeBlockNotifier: _activeBlockNotifier,
              scheme: scheme,
              onTap: () => widget.onTap(_blockStarts[index]),
            );
          },
        );
      },
    );
  }
}

/// 单个阅读排版块：仅当自身段落高亮状态变化时局部 rebuild，
/// 同段落内逐句朗读推进时触发 0 次 rebuild。
class _ReaderBlockItem extends StatefulWidget {
  const _ReaderBlockItem({
    super.key,
    required this.index,
    required this.displayText,
    required this.fontSize,
    required this.activeBlockNotifier,
    required this.scheme,
    required this.onTap,
  });

  final int index;
  final String displayText;
  final double fontSize;
  final ValueNotifier<int> activeBlockNotifier;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  State<_ReaderBlockItem> createState() => _ReaderBlockItemState();
}

class _ReaderBlockItemState extends State<_ReaderBlockItem> {
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    _isActive = widget.activeBlockNotifier.value == widget.index;
    widget.activeBlockNotifier.addListener(_onBlockChanged);
  }

  @override
  void didUpdateWidget(covariant _ReaderBlockItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeBlockNotifier != widget.activeBlockNotifier) {
      oldWidget.activeBlockNotifier.removeListener(_onBlockChanged);
      widget.activeBlockNotifier.addListener(_onBlockChanged);
    }
    _isActive = widget.activeBlockNotifier.value == widget.index;
  }

  @override
  void dispose() {
    widget.activeBlockNotifier.removeListener(_onBlockChanged);
    super.dispose();
  }

  void _onBlockChanged() {
    final bool next = widget.activeBlockNotifier.value == widget.index;
    if (next != _isActive && mounted) {
      setState(() => _isActive = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = widget.scheme;
    final bool isActive = _isActive;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isActive ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: FormulaText(
              widget.displayText,
              style: TextStyle(
                fontSize: widget.fontSize,
                height: 1.85,
                letterSpacing: 0.25,
                fontWeight: isActive ? FontWeight.w500 : FontWeight.normal,
                color:
                    isActive ? scheme.onSecondaryContainer : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
