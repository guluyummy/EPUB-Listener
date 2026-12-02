import 'package:material_ui/material_ui.dart';

import '../models/app_state.dart';
import 'pages/main_shell_page.dart';
import 'pages/settings_page.dart';
import 'theme/app_theme.dart';
import 'widgets/rainbow_flow_effect.dart';

export 'theme/app_theme.dart' show AppThemePalette;

/// 启动准备页：显示当前启动阶段，让用户知道 App 在干活而不是卡死。
class _BootPage extends StatelessWidget {
  const _BootPage({required this.stage});

  final String stage;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.headphones, size: 72, color: scheme.primary),
              const SizedBox(height: 20),
              Text(
                '听书',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: 160,
                child: LinearProgressIndicator(
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                stage,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Text(
                '首次启动需要准备语音模型，请稍候',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// App 根组件：Material You (M3) 主题 + 书架为首页。
class EpubListenerApp extends StatefulWidget {
  const EpubListenerApp({super.key, required this.appState});

  final AppState appState;

  @override
  State<EpubListenerApp> createState() => _EpubListenerAppState();
}

class _EpubListenerAppState extends State<EpubListenerApp>
    with WidgetsBindingObserver {
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      widget.appState.audioHandler.setAppInBackground(true);
    } else if (state == AppLifecycleState.resumed) {
      widget.appState.audioHandler.setAppInBackground(false);
    }
    // App 被系统销毁（detached）时，显式释放 Isolate/AudioPlayer/原生指针。
    if (state == AppLifecycleState.detached && !_disposed) {
      _disposed = true;
      widget.appState.disposeResources();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_disposed) {
      _disposed = true;
      widget.appState.disposeResources();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (BuildContext context, Widget? _) {
        final AppThemePalette palette =
            AppThemePalette.byIndex(widget.appState.themeColorIndex);
        return RainbowFlowController(
          key: const ValueKey('rainbow_flow_global'),
          child: MaterialApp(
            title: '听书',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.system,
          theme: AppThemeBuilder.build(Brightness.light, palette),
          darkTheme: AppThemeBuilder.build(Brightness.dark, palette),
          home: !widget.appState.initialized
              ? _BootPage(stage: widget.appState.bootStage)
              : MainShellPage(appState: widget.appState),
            routes: <String, WidgetBuilder>{
              '/settings': (BuildContext context) =>
                  SettingsPage(appState: widget.appState),
            },
          ),
        );
      },
    );
  }
}
