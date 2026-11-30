// 冒烟测试：启动准备页与书架页都能正常构建（M3 主题）。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:epub_listener/models/app_state.dart';
import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/models/playback_progress.dart';
import 'package:epub_listener/services/audio_handler.dart';
import 'package:epub_listener/services/epub_service.dart';
import 'package:epub_listener/services/storage_service.dart';
import 'package:epub_listener/services/tts_isolate_service.dart';
import 'package:epub_listener/ui/app.dart';
import 'package:epub_listener/ui/pages/bookshelf_page.dart';
import 'package:epub_listener/ui/pages/main_shell_page.dart';
import 'package:epub_listener/ui/widgets/mini_player_bar.dart';
import 'package:epub_listener/ui/widgets/sentence_list_view.dart';

AppState _newAppState() {
  final TtsIsolateService tts = TtsIsolateService();
  return AppState(
    storage: StorageService.instance,
    epub: EpubService(),
    tts: tts,
    audioHandler: BookAudioHandler(ttsService: tts),
  );
}

void main() {
  testWidgets('首帧先显示启动准备页，不等待模型准备', (WidgetTester tester) async {
    // 关键回归点：模型搬运必须在 runApp 之后进行，
    // 否则 192MB 复制会把首帧卡住（真机上表现为「App 打不开」）。
    await tester.pumpWidget(EpubListenerApp(appState: _newAppState()));

    expect(find.text('听书'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('我的书架'), findsNothing);
  });

  testWidgets('书架页可独立渲染', (WidgetTester tester) async {
    final AppState state = _newAppState();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: BookshelfPage(appState: state),
      ),
    );

    expect(find.text('我的书架'), findsWidgets);
    expect(find.text('导入书籍'), findsOneWidget);
  });

  testWidgets('主导航壳：窄屏显示底部 M3 NavigationBar 且无顶栏齿轮，宽屏显示 NavigationRail',
      (WidgetTester tester) async {
    final AppState state = _newAppState();

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MainShellPage(appState: state),
      ),
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byTooltip('设置'), findsNothing);
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    expect(find.byIcon(Icons.pause), findsNothing);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('正在播放'), findsNothing);
    expect(find.byTooltip('导入书籍'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, '导入书籍'), findsNothing);
  });

  testWidgets('迷你播放条：无记录时隐藏，有记录时展示书名进度并支持点击展开', (WidgetTester tester) async {
    final AppState state = _newAppState();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          bottomNavigationBar: MiniPlayerBar(
            appState: state,
            recentBook: null,
            recentProgress: null,
            onOpenPlayer: (Book _, PlaybackProgress? __) {},
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.play_arrow), findsNothing);

    final Book book = Book(
      id: 'book-1',
      filePath: '/tmp/nonexistent.epub',
      title: '测试书籍',
      author: '测试作者',
      chapters: <Chapter>[
        Chapter(index: 0, title: '第一章'),
        Chapter(index: 1, title: '第二章'),
      ],
    );
    const PlaybackProgress progress = PlaybackProgress(
      bookId: 'book-1',
      chapterIndex: 1,
      sentenceIndex: 4,
    );

    Book? openedBook;
    PlaybackProgress? openedProgress;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          bottomNavigationBar: MiniPlayerBar(
            appState: state,
            recentBook: book,
            recentProgress: progress,
            onOpenPlayer: (Book b, PlaybackProgress? p) {
              openedBook = b;
              openedProgress = p;
            },
          ),
        ),
      ),
    );

    expect(find.text('测试书籍'), findsOneWidget);
    expect(find.text('第 2/2 章 · 第 5 句'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.tap(find.text('测试书籍'));
    await tester.pump();
    expect(openedBook?.id, 'book-1');
    expect(openedProgress?.chapterIndex, 1);
  });

  testWidgets('SentenceListView 初始高亮较后句子时自动滚动到视口正中',
      (WidgetTester tester) async {
    final List<String> sentences = List<String>.generate(
      80,
      (int i) => '第 ${i + 1} 句测试正文，用于验证高亮句在重新进入图书时处于屏幕正中。',
    );
    final ValueNotifier<int> currentIndex = ValueNotifier<int>(45);
    addTearDown(currentIndex.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 600,
            child: SentenceListView(
              sentences: sentences,
              currentIndex: currentIndex,
              onTap: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder targetFinder = find.text('46');
    expect(targetFinder, findsOneWidget);
    final double centerY = tester.getCenter(targetFinder).dy;
    expect(centerY, inInclusiveRange(220.0, 380.0));
  });

  testWidgets('深灰主题预设使用纯中性灰层级（仿 YouTube 深色模式）', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final int grayIndex = AppThemePalette.presets
        .indexWhere((AppThemePalette p) => p.name == '深灰');
    expect(grayIndex, greaterThanOrEqualTo(0));
    expect(AppThemePalette.presets[grayIndex].isNeutralGray, isTrue);

    final AppState state = _newAppState();
    await state.setThemeColorIndex(grayIndex);

    await tester.pumpWidget(EpubListenerApp(appState: state));
    final MaterialApp app =
        tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.darkTheme?.colorScheme.surface, const Color(0xFF0F0F0F));
    expect(
      app.darkTheme?.colorScheme.surfaceContainerHigh,
      const Color(0xFF272727),
    );
  });
}
