import 'package:material_ui/material_ui.dart';

import '../../services/audio_handler.dart';

/// 底部播控栏：播放/暂停、上下句、加减速、音色、缓存、定时、章节目录入口。
///
/// 倍速、音色与睡眠定时通过 showModalBottomSheet（showDragHandle）弹出。
class PlayerControls extends StatelessWidget {
  const PlayerControls({
    super.key,
    required this.handler,
    required this.onShowChapters,
    required this.speakerCount,
    this.speakerNames = const <String>[],
  });

  final BookAudioHandler handler;
  final VoidCallback onShowChapters;
  final int speakerCount;
  final List<String> speakerNames;

  static const List<double> speeds = <double>[0.8, 1.0, 1.2, 1.5, 1.8, 2.0];
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.5;
  static const double speedStep = 0.1;

  void _stepSpeed(double current, double delta) {
    final double next =
        ((current + delta).clamp(minSpeed, maxSpeed) * 10).round() / 10.0;
    handler.setSpeed(next);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    ValueListenableBuilder<bool>(
                      valueListenable: handler.playingNotifier,
                      builder: (BuildContext context, bool playing, Widget? _) {
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            IconButton.filledTonal(
                              onPressed: () => handler.skipToPrevious(),
                              icon: const Icon(Icons.skip_previous),
                              tooltip: '上一句',
                            ),
                            const SizedBox(width: 12),
                            IconButton.filled(
                              onPressed: () =>
                                  playing ? handler.pause() : handler.play(),
                              icon: Icon(
                                  playing ? Icons.pause : Icons.play_arrow),
                              tooltip: playing ? '暂停' : '播放',
                              style: IconButton.styleFrom(
                                minimumSize: const Size(52, 52),
                              ),
                              iconSize: 28,
                            ),
                            const SizedBox(width: 12),
                            IconButton.filledTonal(
                              onPressed: () => handler.skipToNext(),
                              icon: const Icon(Icons.skip_next),
                              tooltip: '下一句',
                            ),
                            const SizedBox(width: 16),
                            _buildSpeedStepper(context, scheme),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: <Widget>[
                        _OptionButton(
                          icon: Icons.record_voice_over,
                          label: '音色',
                          onTap: () => _showSpeakerSheet(context),
                        ),
                        _buildCacheButton(),
                        _buildSleepButton(context),
                        _OptionButton(
                          icon: Icons.list,
                          label: '目录',
                          onTap: onShowChapters,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCacheButton() {
    return ValueListenableBuilder<ChapterCacheState>(
      valueListenable: handler.chapterCacheNotifier,
      builder: (BuildContext context, ChapterCacheState cache, Widget? _) {
        final IconData icon;
        final String label;
        if (cache.isComplete) {
          icon = Icons.download_done;
          label = '已缓存';
        } else if (cache.isCaching) {
          icon = Icons.downloading;
          label = '${cache.cachedCount}/${cache.totalCount}';
        } else {
          icon = Icons.download_for_offline_outlined;
          label = '缓存';
        }
        return _OptionButton(
          icon: icon,
          label: label,
          onTap: () => handler.toggleChapterCache(),
        );
      },
    );
  }

  Widget _buildSleepButton(BuildContext context) {
    return ValueListenableBuilder<SleepTimerState>(
      valueListenable: handler.sleepTimerNotifier,
      builder: (BuildContext context, SleepTimerState sleep, Widget? _) {
        final String label;
        if (sleep.afterChapter) {
          label = '播完本章';
        } else if (sleep.remainingSeconds > 0) {
          final int min = sleep.remainingSeconds ~/ 60;
          final int sec = sleep.remainingSeconds % 60;
          label =
              '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
        } else {
          label = '定时';
        }
        return _OptionButton(
          icon: sleep.isActive ? Icons.bedtime : Icons.bedtime_outlined,
          label: label,
          onTap: () => _showSleepSheet(context),
        );
      },
    );
  }

  /// 一键减速 / 倍速直显 / 一键加速条（点击中间倍速数字仍可弹层选预设）。
  Widget _buildSpeedStepper(BuildContext context, ColorScheme scheme) {
    return ValueListenableBuilder<double>(
      valueListenable: handler.speedNotifier,
      builder: (BuildContext context, double current, Widget? _) {
        final bool canSlow = current > minSpeed + 0.01;
        final bool canFast = current < maxSpeed - 0.01;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            IconButton(
              onPressed: canSlow ? () => _stepSpeed(current, -speedStep) : null,
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: '减速',
              visualDensity: VisualDensity.compact,
            ),
            ActionChip(
              avatar: Icon(Icons.speed, size: 16, color: scheme.primary),
              label: Text('${current.toStringAsFixed(1)}x'),
              onPressed: () => _showSpeedSheet(context),
            ),
            IconButton(
              onPressed: canFast ? () => _stepSpeed(current, speedStep) : null,
              icon: const Icon(Icons.add_circle_outline),
              tooltip: '加速',
              visualDensity: VisualDensity.compact,
            ),
          ],
        );
      },
    );
  }

  void _showSpeedSheet(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '播放倍速',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<double>(
              valueListenable: handler.speedNotifier,
              builder: (BuildContext context, double current, Widget? _) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: speeds.map((double s) {
                    return ListTile(
                      title: Text('${s.toStringAsFixed(1)}x'),
                      trailing: (current - s).abs() < 0.01
                          ? Icon(Icons.check, color: scheme.primary)
                          : null,
                      onTap: () {
                        handler.setSpeed(s);
                        Navigator.pop(context);
                      },
                    );
                  }).toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showSleepSheet(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final SleepTimerState current = handler.sleepTimerNotifier.value;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '睡眠定时',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              title: const Text('不开启'),
              trailing: !current.isActive
                  ? Icon(Icons.check, color: scheme.primary)
                  : null,
              onTap: () {
                handler.cancelSleepTimer();
                Navigator.pop(context);
              },
            ),
            ListTile(
              title: const Text('播完本章后停止'),
              trailing: current.afterChapter
                  ? Icon(Icons.check, color: scheme.primary)
                  : null,
              onTap: () {
                handler.setSleepAfterChapter();
                Navigator.pop(context);
              },
            ),
            for (final int min in const <int>[15, 30, 45, 60])
              ListTile(
                title: Text('$min 分钟后停止'),
                onTap: () {
                  handler.setSleepTimerMinutes(min);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showSpeakerSheet(BuildContext context) {
    if (speakerCount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('模型未加载，无法切换音色')),
      );
      return;
    }
    if (speakerCount == 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前 Matcha 引擎为单音色模型（sid=0），如需切换音色请在设置启用在线 API'),
        ),
      );
      return;
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int currentId = handler.speakerId.clamp(0, speakerCount - 1);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              '选择音色',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: speakerCount,
                itemBuilder: (BuildContext context, int id) {
                  final bool selected = id == currentId;
                  final String label =
                      (id < speakerNames.length && speakerNames[id].isNotEmpty)
                          ? '音色 $id · ${speakerNames[id]}'
                          : '音色 $id';
                  return ListTile(
                    title: Text(label),
                    trailing: selected
                        ? Icon(Icons.check, color: scheme.primary)
                        : null,
                    onTap: () {
                      handler.setSpeakerId(id);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: scheme.primary, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
