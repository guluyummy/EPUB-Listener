import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../services/tts_isolate_service.dart';
import '../../widgets/google_ai_glow_container.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_sections.dart';

/// 模型设置页：选择模型目录、展示必需文件就绪状态、测试发音。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.appState});

  final AppState appState;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const String _testSentence = '你好，离线听书引擎已就绪';

  List<String> get _displayFiles {
    return const <String>[
      ...KokoroModelConfig.matchaRequiredFiles,
      KokoroModelConfig.dataDirName,
    ];
  }

  /// 缺失项缓存：只在进入页面/选择目录后刷新一次。
  Set<String> _missing = const <String>{};

  bool _testing = false;
  int _cacheCount = 0;
  int _cacheBytes = 0;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
    _refreshCacheStats();
  }

  Future<void> _refreshCacheStats() async {
    try {
      final ({int count, int bytes}) stats =
          await TtsIsolateService.getCacheStats();
      if (!mounted) return;
      setState(() {
        _cacheCount = stats.count;
        _cacheBytes = stats.bytes;
      });
    } catch (e) {
      debugPrint('[Settings] 统计缓存失败: $e');
    }
  }

  Future<void> _clearAudioCache() async {
    final int removed =
        await TtsIsolateService.cleanStaleCache(maxAge: Duration.zero);
    await _refreshCacheStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已清理 $removed 个音频缓存文件')),
    );
  }

  /// 刷新文件就绪状态（仅在必要时执行磁盘 IO）。
  ///
  /// 之前在每个 ListTile 的 build 里都调 missingFiles()（内部 listSync +
  /// 多次 existsSync），5 个文件就是 25+ 次同步 IO 跑在 UI 线程，
  /// 真机上会明显掉帧甚至 ANR。
  void _refreshStatus() {
    final KokoroModelConfig? config =
        widget.appState.engineSelection.buildConfig(
      numThreads: widget.appState.numThreads,
    );
    if (config == null) {
      _missing = _displayFiles.toSet();
      return;
    }
    _missing = config.missingFiles().toSet();
  }

  Future<void> _pickModelDir() async {
    try {
      final Uri? uri = await FilePicker.pickDirectory(
        dialogTitle: '选择 Kokoro 模型目录',
      );
      if (uri == null) return;
      if (uri.scheme != 'file') {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请选择文件系统中的模型目录，不支持内容 URI')),
        );
        return;
      }
      final String dir = uri.toFilePath();
      await widget.appState.setupModel(dir);
      if (!mounted) return;
      setState(_refreshStatus);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.appState.ttsReady ? '模型加载成功' : '模型未就绪，请检查下方文件状态',
          ),
        ),
      );
    } catch (e) {
      debugPrint('[Settings] 选择模型目录失败: $e');
    }
  }

  /// 手动输入模型目录路径。
  ///
  /// 系统目录选择器在部分 ROM（尤其 Android 11+ 分区存储）上要么给出
  /// `content://` 树 URI（sherpa-onnx 的 C++ 侧无法读取），要么根本不让
  /// 进入 `/sdcard` 下的模型目录。留一个手输入口作为最后保障。
  Future<void> _inputModelDir() async {
    final TextEditingController controller = TextEditingController(
      text: widget.appState.modelDir ?? '',
    );
    final String? input = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('手动输入模型路径'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: '模型目录绝对路径',
            hintText: '/storage/emulated/0/Download/kokoro',
            helperText: '目录内需含 model.int8.onnx / voices.bin / tokens.txt 等',
            helperMaxLines: 2,
          ),
          onSubmitted: (String value) => Navigator.pop(context, value.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();

    final String dir = (input ?? '').trim();
    if (dir.isEmpty) return;
    if (!Directory(dir).existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('目录不存在: $dir')),
      );
      return;
    }

    try {
      await widget.appState.setupModel(dir);
      if (!mounted) return;
      setState(_refreshStatus);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.appState.ttsReady ? '模型加载成功' : '模型未就绪，请检查下方文件状态',
          ),
        ),
      );
    } catch (e) {
      debugPrint('[Settings] 手动设置模型路径失败: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('加载失败: $e')),
      );
    }
  }

  Future<void> _testTts() async {
    if (!widget.appState.ttsReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先配置并加载模型')),
      );
      return;
    }
    setState(() => _testing = true);
    try {
      final int start = DateTime.now().millisecondsSinceEpoch;
      // 合成并真正播放，否则「测试发音」在真机上听不到声音、无法验证链路。
      await widget.appState.audioHandler.playPreview(_testSentence);
      final int elapsed = DateTime.now().millisecondsSinceEpoch - start;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('正在播放测试音频（合成耗时 ${elapsed}ms）')),
      );
    } catch (e) {
      debugPrint('[Settings] 测试发音失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('测试发音失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool rainbowTheme =
        Theme.of(context).extension<AppThemeExtension>()?.isRainbow ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('模型设置')),
      body: ListenableBuilder(
        listenable: widget.appState,
        builder: (BuildContext context, Widget? _) => ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            _sectionTitle('朗读引擎', scheme),
            TtsEngineCard(appState: widget.appState),
            const SizedBox(height: 24),
            _sectionTitle('阅读与性能', scheme),
            ReaderPerformanceCard(
              appState: widget.appState,
              cacheCount: _cacheCount,
              cacheBytes: _cacheBytes,
              onClearCache: _clearAudioCache,
            ),
            const SizedBox(height: 24),
            _sectionTitle('离线语音模型', scheme),
            Card.filled(
              elevation: 0,
              color: scheme.surfaceContainer,
              surfaceTintColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const SettingsLeadingIcon(Icons.folder_outlined),
                      title: const Text('模型目录'),
                      subtitle: Text(
                        widget.appState.modelDir ?? '未设置',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: scheme.onSurfaceVariant),
                      ),
                      trailing: OutlinedButton(
                        onPressed: _pickModelDir,
                        child: const Text('选择'),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ListTile(
                      leading: const SettingsLeadingIcon(
                          Icons.edit_location_alt_outlined),
                      title: const Text('手动输入路径'),
                      subtitle: Text(
                        '目录选择器不可用或返回 content:// 时使用',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: OutlinedButton(
                        onPressed: _inputModelDir,
                        child: const Text('输入'),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ListTile(
                      leading: SettingsLeadingIcon(
                        widget.appState.ttsReady
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: widget.appState.ttsReady
                            ? scheme.onSurfaceVariant
                            : scheme.error,
                      ),
                      title: const Text('引擎状态'),
                      trailing: _SemanticStatusBadge(
                        ready: widget.appState.ttsReady,
                        label: widget.appState.ttsReady
                            ? (widget.appState.tts.epLabel.isNotEmpty
                                ? '已就绪 · ${widget.appState.tts.epLabel}'
                                : '已就绪')
                            : '未就绪',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            _sectionTitle('必需文件', scheme),
            Card.filled(
              elevation: 0,
              color: scheme.surfaceContainer,
              surfaceTintColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide.none,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: _buildFileTiles(scheme),
                ),
              ),
            ),
            if (widget.appState.error != null) ...<Widget>[
              const SizedBox(height: 16),
              Card(
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    widget.appState.error!,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            ValueListenableBuilder<bool>(
              valueListenable:
                  widget.appState.audioHandler.previewAudioNotifier,
              builder: (context, speaking, child) => GoogleAiGlowContainer(
                isActive: rainbowTheme && speaking,
                borderRadius: 28.0,
                backgroundColor: const Color(0xFF1B2026),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: _testing ? null : _testTts,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (_testing)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFE8EAED),
                              ),
                            )
                          else
                            const Icon(
                              Icons.volume_up,
                              size: 20,
                              color: Color(0xFFE8EAED),
                            ),
                          const SizedBox(width: 8),
                          Text(
                            _testing ? '合成中…' : '测试发音',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFE8EAED),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '将朗读：「你好，离线听书引擎已就绪」',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            _sectionTitle('界面配色（Material 3）', scheme),
            ThemePaletteCard(appState: widget.appState),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildFileTiles(ColorScheme scheme) {
    final List<Widget> tiles = <Widget>[];
    for (final String name in _displayFiles) {
      final bool ready = !_missing.contains(name);
      if (tiles.isNotEmpty) tiles.add(const SizedBox(height: 2));
      tiles.add(
        ListTile(
          dense: true,
          leading: SettingsLeadingIcon(
            ready ? Icons.check_circle_outline : Icons.cancel_outlined,
            color: ready ? const Color(0xFF9AA0A6) : scheme.error,
          ),
          title: Text(name, style: const TextStyle(fontSize: 14)),
          trailing: _SemanticStatusBadge(
            ready: ready,
            label: ready ? '就绪' : '缺失',
          ),
        ),
      );
    }
    return tiles;
  }

  Widget _sectionTitle(String text, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: scheme.primary,
        ),
      ),
    );
  }
}

/// 统一暗色语义状态徽章（用于「引擎状态」与「必需文件」状态标签）。
class _SemanticStatusBadge extends StatelessWidget {
  const _SemanticStatusBadge({
    required this.ready,
    required this.label,
  });

  final bool ready;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;

    final Color bgColor = ready
        ? (isDark ? const Color(0xFF282A2C) : const Color(0xFFE8EAED))
        : scheme.error.withValues(alpha: 0.14);
    final Color borderColor = ready
        ? (isDark ? const Color(0xFF3C4043) : const Color(0xFFBDC1C6))
        : scheme.error.withValues(alpha: 0.28);
    final Color textColor = ready
        ? (isDark ? const Color(0xFFE5E7EB) : const Color(0xFF3C4043))
        : (isDark ? const Color(0xFFF28B82) : scheme.error);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border:
            ready && isDark ? null : Border.all(color: borderColor, width: 0.5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textColor,
          height: 1.2,
        ),
      ),
    );
  }
}
