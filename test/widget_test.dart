import 'package:epub_listener/models/app_state.dart';
import 'package:epub_listener/services/audio_handler.dart';
import 'package:epub_listener/services/epub_service.dart';
import 'package:epub_listener/services/storage_service.dart';
import 'package:epub_listener/services/tts_isolate_service.dart';
import 'package:epub_listener/ui/app.dart';
import 'package:flutter_test/flutter_test.dart';

/// 避免无头测试环境下 just_audio 平台通道挂起的轻量桩实现。
class _StubAudioHandler extends BookAudioHandler {
  _StubAudioHandler({required super.ttsService});

  @override
  Future<void> disposeResources() async {}
}

void main() {
  testWidgets('应用显示启动界面', (WidgetTester tester) async {
    final TtsIsolateService tts = TtsIsolateService();
    final AppState appState = AppState(
      storage: StorageService.instance,
      epub: EpubService(),
      tts: tts,
      audioHandler: _StubAudioHandler(ttsService: tts),
    );

    await tester.pumpWidget(EpubListenerApp(appState: appState));
    expect(find.byType(EpubListenerApp), findsOneWidget);
    expect(find.textContaining('准备'), findsWidgets);

    await appState.disposeResources();
  });
}
