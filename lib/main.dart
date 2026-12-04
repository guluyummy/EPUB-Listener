import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'models/app_state.dart';
import 'models/book.dart';
import 'services/audio_handler.dart';
import 'services/epub_service.dart';
import 'services/storage_service.dart';
import 'services/tts_isolate_service.dart';
import 'ui/app.dart';
import 'utils/app_constants.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final TtsIsolateService tts = TtsIsolateService();
  final BookAudioHandler handler = BookAudioHandler(ttsService: tts);

  // 注册 audio_service，启用通知栏/锁屏播控与息屏后台保活。
  // 失败也不能挡住启动：降级为前台播放，至少让界面能打开。
  try {
    await AudioService.init(
      builder: () => handler,
      config: AudioServiceConfig(
        androidNotificationChannelId: AppConstants.audioNotificationChannelId,
        androidNotificationChannelName:
            AppConstants.audioNotificationChannelName,
        androidNotificationIcon: 'mipmap/ic_launcher',
        // 暂停时常驻前台，避免 Android 12+ 后台重启前台服务抛异常
        androidStopForegroundOnPause: false,
      ),
    );
  } catch (e) {
    debugPrint('[Main] AudioService 初始化失败，降级为前台播放: $e');
  }

  final AppState appState = AppState(
    storage: StorageService.instance,
    epub: EpubService(),
    tts: tts,
    audioHandler: handler,
  );

  // 本章播完自动续播下一章：注入章节加载回调。
  // 用回调而不是让 services 直接依赖 AppState，避免层级反向依赖。
  handler.setChapterLoader(
    (Book book, int chapterIndex) =>
        appState.loadChapterSentences(book: book, chapterIndex: chapterIndex),
  );

  // 关键：先把界面画出来，再在首帧之后准备模型。
  // 首次启动要把 192MB 内置模型复制到私有目录，若放在 runApp 之前，
  // 启动画面会长时间空白，真机上直接表现为「App 打不开」。
  runApp(EpubListenerApp(appState: appState));

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(appState.initialize());
  });
}
