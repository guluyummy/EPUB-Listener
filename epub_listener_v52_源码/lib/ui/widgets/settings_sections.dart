import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../utils/wav_util.dart';
import '../app.dart';
import 'tts_engine_card.dart';

export 'tts_engine_card.dart' show SettingsLeadingIcon, TtsEngineCard;

/// 设置页「界面配色（Material 3）」选择卡片。
class ThemePaletteCard extends StatelessWidget {
  const ThemePaletteCard({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final int selectedIndex = appState.themeColorIndex;

    return Card.filled(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: SizedBox(
          height: 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: AppThemePalette.presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int index) {
              final AppThemePalette preset = AppThemePalette.presets[index];
              final bool selected = index == selectedIndex;
              final Color swatchColor =
                  Theme.of(context).brightness == Brightness.dark
                      ? preset.darkSeed
                      : preset.lightSeed;
              final Color checkColor = swatchColor.computeLuminance() > 0.45
                  ? Colors.black
                  : Colors.white;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => appState.setThemeColorIndex(index),
                child: SizedBox(
                  width: 56,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 38,
                            height: 38,
                            padding: selected
                                ? const EdgeInsets.all(2.5)
                                : EdgeInsets.zero,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: selected
                                  ? Border.all(
                                      color: scheme.primary,
                                      width: 2,
                                    )
                                  : null,
                            ),
                            child: preset.isRainbow
                                ? DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: const SweepGradient(
                                        colors: <Color>[
                                          Color(0xFFEA4335), // 红
                                          Color(0xFFFBBC04), // 黄
                                          Color(0xFF34A853), // 绿
                                          Color(0xFF4285F4), // 蓝
                                          Color(0xFF9C27B0), // 紫
                                          Color(0xFFFF6D00), // 橙
                                          Color(0xFFEA4335), // 回到红
                                        ],
                                        stops: <double>[
                                          0.0,
                                          0.17,
                                          0.33,
                                          0.5,
                                          0.67,
                                          0.83,
                                          1.0
                                        ],
                                      ),
                                    ),
                                    child: selected
                                        ? const Center(
                                            child: Icon(
                                              Icons.check,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                          )
                                        : null,
                                  )
                                : DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: swatchColor,
                                      shape: BoxShape.circle,
                                    ),
                                    child: selected
                                        ? Center(
                                            child: Icon(
                                              Icons.check,
                                              color: checkColor,
                                              size: 18,
                                            ),
                                          )
                                        : null,
                                  ),
                          ),
                        ),
                      ),
                      Text(
                        preset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.normal,
                          color: selected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 设置页「阅读与性能」卡片：字号、CPU 推理线程数、音频缓存管理。
class ReaderPerformanceCard extends StatelessWidget {
  const ReaderPerformanceCard({
    super.key,
    required this.appState,
    required this.cacheCount,
    required this.cacheBytes,
    required this.onClearCache,
  });

  final AppState appState;
  final int cacheCount;
  final int cacheBytes;
  final VoidCallback onClearCache;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String cacheSizeMb = (cacheBytes / (1024 * 1024)).toStringAsFixed(1);

    return Card.filled(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: <Widget>[
            ListTile(
              leading: const SettingsLeadingIcon(Icons.text_fields_outlined),
              title: const Text('正文字号'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<double>(
                    showSelectedIcon: true,
                    segments: const <ButtonSegment<double>>[
                      ButtonSegment<double>(value: 15.0, label: Text('小')),
                      ButtonSegment<double>(value: 17.0, label: Text('中')),
                      ButtonSegment<double>(value: 20.0, label: Text('大')),
                      ButtonSegment<double>(value: 23.0, label: Text('特大')),
                    ],
                    selected: <double>{appState.fontSize},
                    onSelectionChanged: (Set<double> value) {
                      appState.setFontSize(value.first);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            ListTile(
              leading:
                  const SettingsLeadingIcon(Icons.chrome_reader_mode_outlined),
              title: const Text('阅读视图'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    showSelectedIcon: true,
                    segments: const <ButtonSegment<bool>>[
                      ButtonSegment<bool>(value: false, label: Text('单句模式')),
                      ButtonSegment<bool>(value: true, label: Text('整篇阅读')),
                    ],
                    selected: <bool>{appState.readerMode},
                    onSelectionChanged: (Set<bool> value) {
                      appState.setReaderMode(value.first);
                    },
                  ),
                ),
              ),
            ),
            if (!appState.apiConfig.isApiMode) ...<Widget>[
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.memory_outlined),
                title: const Text('CPU 推理线程'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<int>(
                      showSelectedIcon: true,
                      segments: <ButtonSegment<int>>[
                        ButtonSegment<int>(
                          value: 2,
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const <Widget>[
                              Icon(Icons.check, size: 13),
                              SizedBox(width: 3),
                              Text('2核', maxLines: 1),
                            ],
                          ),
                        ),
                        ButtonSegment<int>(
                          value: 4,
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const <Widget>[
                              Icon(Icons.check, size: 13),
                              SizedBox(width: 3),
                              Text('4核', maxLines: 1),
                            ],
                          ),
                        ),
                        ButtonSegment<int>(
                          value: 6,
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const <Widget>[
                              Icon(Icons.check, size: 13),
                              SizedBox(width: 3),
                              Text('6核', maxLines: 1),
                            ],
                          ),
                        ),
                        ButtonSegment<int>(
                          value: 8,
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const <Widget>[
                              Icon(Icons.check, size: 13),
                              SizedBox(width: 3),
                              Text('8核', maxLines: 1),
                            ],
                          ),
                        ),
                      ],
                      selected: <int>{
                        const <int>{2, 4, 6, 8}.contains(appState.numThreads)
                            ? appState.numThreads
                            : 4,
                      },
                      onSelectionChanged: (Set<int> value) {
                        appState.setNumThreads(value.first);
                      },
                    ),
                  ),
                ),
              ),
            ],
            if (!appState.apiConfig.isApiMode) ...<Widget>[
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.graphic_eq_outlined),
                title: const Text('音质处理'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SegmentedButton<AudioDenoiseLevel>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const <ButtonSegment<AudioDenoiseLevel>>[
                          ButtonSegment<AudioDenoiseLevel>(
                            value: AudioDenoiseLevel.off,
                            label: Text('关闭去噪', maxLines: 1),
                          ),
                          ButtonSegment<AudioDenoiseLevel>(
                            value: AudioDenoiseLevel.light,
                            label: Text('轻度去噪', maxLines: 1),
                          ),
                          ButtonSegment<AudioDenoiseLevel>(
                            value: AudioDenoiseLevel.deep,
                            label: Text('深度降噪', maxLines: 1),
                          ),
                        ],
                        selected: <AudioDenoiseLevel>{appState.denoiseLevel},
                        onSelectionChanged: (Set<AudioDenoiseLevel> value) {
                          appState.setDenoiseLevel(value.first);
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(
                        switch (appState.denoiseLevel) {
                          AudioDenoiseLevel.off => '保留原始合成输出，仅做增益与淡入淡出',
                          AudioDenoiseLevel.light => '轻度去除高频嘶声，保留字间气声与连读',
                          AudioDenoiseLevel.deep => '强力压制句间底噪，适合安静环境',
                        },
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            SwitchListTile(
              secondary: const SettingsLeadingIcon(Icons.speed_outlined),
              title: const Text('合成速率浮窗'),
              subtitle: Text(
                '在播放页显示实时 token/s 与合成耗时',
                style: TextStyle(
                    fontSize: 13, height: 1.35, color: scheme.onSurfaceVariant),
              ),
              value: appState.showPerfOverlay,
              onChanged: appState.setShowPerfOverlay,
            ),
            const SizedBox(height: 4),
            ListTile(
              leading: const SettingsLeadingIcon(Icons.storage_outlined),
              title: const Text('音频缓存'),
              subtitle: Text(
                '$cacheCount 个文件 · $cacheSizeMb MB',
                style: TextStyle(
                    fontSize: 13, height: 1.35, color: scheme.onSurfaceVariant),
              ),
              trailing: PillActionButton(
                label: '清空',
                onPressed: cacheCount > 0 ? onClearCache : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
