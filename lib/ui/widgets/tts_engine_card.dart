import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import '../../models/tts_api_config.dart';
import '../../services/online_tts_service.dart';

/// 设置页「朗读引擎与外接 API」卡片：支持本地 Kokoro 与 Qwen-TTS / OpenAI 兼容 API 切换。
class TtsEngineCard extends StatelessWidget {
  const TtsEngineCard({
    super.key,
    required this.appState,
  });

  final AppState appState;

  Future<void> _editField(
    BuildContext context, {
    required String title,
    required String initialValue,
    required String hint,
    required ValueChanged<String> onSaved,
    bool obscure = false,
  }) async {
    final TextEditingController controller =
        TextEditingController(text: initialValue);
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: obscure,
          maxLines: obscure ? 1 : 2,
          minLines: 1,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (String v) => Navigator.pop(context, v.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) onSaved(result);
  }

  String _maskKey(String key) {
    final String trimmed = key.trim();
    if (trimmed.isEmpty) return '未设置（点击填写）';
    if (trimmed.length <= 8) return '••••••••';
    return '${trimmed.substring(0, 4)}••••${trimmed.substring(trimmed.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TtsApiConfig config = appState.apiConfig;

    return Card.filled(
      elevation: 0,
      color: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: <Widget>[
            ListTile(
              leading:
                  const SettingsLeadingIcon(Icons.record_voice_over_outlined),
              title: const Text('引擎模式'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<TtsEngineMode>(
                    showSelectedIcon: false,
                    segments: const <ButtonSegment<TtsEngineMode>>[
                      ButtonSegment<TtsEngineMode>(
                        value: TtsEngineMode.matcha,
                        label: Text('Matcha'),
                      ),
                      ButtonSegment<TtsEngineMode>(
                        value: TtsEngineMode.api,
                        label: Text('在线'),
                      ),
                    ],
                    selected: <TtsEngineMode>{config.mode},
                    onSelectionChanged: (Set<TtsEngineMode> value) {
                      appState
                          .updateApiConfig(config.copyWith(mode: value.first));
                    },
                  ),
                ),
              ),
            ),
            if (config.isMatchaMode)
              ListTile(
                leading: const SettingsLeadingIcon(Icons.bolt_outlined),
                title: const Text(
                  'Matcha 极速（默认）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '中英混读 · 最省电，适合后台长播',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
              ),
            if (config.isApiMode)
              ListTile(
                leading: const SettingsLeadingIcon(Icons.cloud_outlined),
                title: const Text(
                  '在线语音合成',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '支持自建 mlx-audio / OpenAI / 百炼接口 · 自动附加 Bearer 鉴权',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
              ),
            if (config.isApiMode) ...<Widget>[
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.hub_outlined),
                title: const Text('接口协议'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<TtsApiProvider>(
                      showSelectedIcon: false,
                      segments: const <ButtonSegment<TtsApiProvider>>[
                        ButtonSegment<TtsApiProvider>(
                          value: TtsApiProvider.qwen,
                          label: Text('Qwen-TTS'),
                        ),
                        ButtonSegment<TtsApiProvider>(
                          value: TtsApiProvider.openai,
                          label: Text('OpenAI 兼容'),
                        ),
                      ],
                      selected: <TtsApiProvider>{config.provider},
                      onSelectionChanged: (Set<TtsApiProvider> value) {
                        appState.updateApiConfig(
                            config.switchProvider(value.first));
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.key_outlined),
                title: const Text('API Key'),
                subtitle: Text(
                  _maskKey(config.apiKey),
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
                trailing: Icon(Icons.edit_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                onTap: () => _editField(
                  context,
                  title: '设置 API Key（密码）',
                  initialValue: config.apiKey,
                  hint: '填密码或 sk-...（无需带 Bearer 前缀）',
                  obscure: true,
                  onSaved: (String v) => appState
                      .updateApiConfig(config.copyWith(apiKey: v.trim())),
                ),
              ),
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.link_outlined),
                title: const Text('接口地址 (Base URL)'),
                subtitle: Text(
                  config.baseUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
                trailing: Icon(Icons.edit_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                onTap: () => _editField(
                  context,
                  title: '设置接口地址',
                  initialValue: config.baseUrl,
                  hint: 'http://VPS_IP:38492/v1/audio/speech',
                  onSaved: (String v) => appState
                      .updateApiConfig(config.copyWith(baseUrl: v.trim())),
                ),
              ),
              const SizedBox(height: 4),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.auto_awesome_outlined),
                title: const Text('模型 / 音色'),
                subtitle: Text(
                  '${config.model} · ${config.voice}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PillActionButton(
                      label: '模型',
                      onPressed: () => _editField(
                        context,
                        title: '设置模型名',
                        initialValue: config.model,
                        hint: 'tts-1 / qwen3-tts-flash',
                        onSaved: (String v) => appState
                            .updateApiConfig(config.copyWith(model: v.trim())),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PillActionButton(
                      label: '音色',
                      onPressed: () => _editField(
                        context,
                        title: '设置音色名',
                        initialValue: config.voice,
                        hint: 'alloy / Cherry',
                        onSaved: (String v) => appState
                            .updateApiConfig(config.copyWith(voice: v.trim())),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              ListTile(
                leading:
                    const SettingsLeadingIcon(Icons.wifi_tethering_outlined),
                title: const Text('测试在线接口'),
                subtitle: Text(
                  '发送测试请求验证 VPS 鉴权与音频返回',
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant),
                ),
                trailing: const Icon(Icons.play_arrow_outlined),
                onTap: () async {
                  final ScaffoldMessengerState messenger =
                      ScaffoldMessenger.of(context);
                  final OnlineTtsService tester = OnlineTtsService();
                  try {
                    final int bytes = await tester.testConnection(config);
                    messenger.showSnackBar(
                      SnackBar(content: Text('在线接口连通成功（收到 $bytes 字节音频）')),
                    );
                  } catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('连接失败: $e')),
                    );
                  } finally {
                    tester.dispose();
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 设置项统一定位的前置线性图标（22dp 居中于 24dp 轴线，配合 16dp 间距）。
class SettingsLeadingIcon extends StatelessWidget {
  const SettingsLeadingIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: Center(
        child: Icon(
          icon,
          size: 22,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class PillActionButton extends StatelessWidget {
  const PillActionButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: onPressed != null
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: onPressed != null
                  ? scheme.onSurface
                  : scheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }
}
