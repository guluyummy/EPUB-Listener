import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/models/playback_progress.dart';
import 'package:epub_listener/ui/theme/app_theme.dart';
import 'package:epub_listener/ui/widgets/book_cards.dart';
import 'package:epub_listener/widgets/google_ai_glow_container.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Rewritten 6-Scheme M3 Dark Theme & Palette Picker', () {
    test('All 6 palettes share neutral dark skeleton and transparent surfaceTint', () {
      for (final AppThemePalette palette in AppThemePalette.presets) {
        final ThemeData dark = AppThemeBuilder.build(Brightness.dark, palette);
        expect(dark.scaffoldBackgroundColor, const Color(0xFF131314));
        expect(dark.colorScheme.surface, const Color(0xFF131314));
        expect(dark.colorScheme.surfaceContainer, const Color(0xFF1E1F20));
        expect(dark.colorScheme.surfaceContainerHigh, const Color(0xFF28282C));
        expect(dark.colorScheme.onSurface, const Color(0xFFE3E3E3));
        expect(dark.colorScheme.onSurfaceVariant, const Color(0xFF9AA0A6));
        expect(dark.colorScheme.outlineVariant, const Color(0xFF2E3032));
        expect(dark.navigationBarTheme.backgroundColor, const Color(0xFF18191A));
        expect(dark.navigationBarTheme.elevation, 0);
        expect(dark.cardTheme.surfaceTintColor, Colors.transparent);
        expect(dark.navigationBarTheme.surfaceTintColor, Colors.transparent);
        expect(dark.dialogTheme.surfaceTintColor, Colors.transparent);
        expect(dark.bottomSheetTheme.surfaceTintColor, Colors.transparent);
      }
    });

    test('Seeded schemes produce distinct dynamic highlights while DarkGrey/Rainbow stay monochrome', () {
      final ThemeData sage = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.sage));
      final ThemeData qingdai = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.qingdai));
      final ThemeData indigo = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.indigo));
      final ThemeData xuanmo = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.xuanmo));
      final ThemeData darkGrey = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.darkGrey));
      final ThemeData rainbow = AppThemeBuilder.build(
          Brightness.dark, AppThemePalette.byId(AppThemeId.rainbow));

      expect(
        <Color>{
          sage.colorScheme.primary,
          qingdai.colorScheme.primary,
          indigo.colorScheme.primary,
          xuanmo.colorScheme.primary,
        }.length,
        4,
      );

      for (final ThemeData mono in <ThemeData>[darkGrey, rainbow]) {
        expect(mono.navigationBarTheme.indicatorColor, const Color(0xFF282A2C));
        expect(
          mono.navigationBarTheme.iconTheme
              ?.resolve(<WidgetState>{WidgetState.selected})?.color,
          const Color(0xFFE3E3E3),
        );
        expect(
          mono.navigationBarTheme.labelTextStyle
              ?.resolve(<WidgetState>{WidgetState.selected})?.color,
          const Color(0xFFE3E3E3),
        );
        expect(
          mono.segmentedButtonTheme.style?.backgroundColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFF333537),
        );
        expect(
          mono.switchTheme.trackColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFF5A5D62),
        );
        expect(
          mono.switchTheme.thumbColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFFE3E3E3),
        );
        expect(mono.progressIndicatorTheme.color, const Color(0xFFC4C7C5));
      }

      expect(
        darkGrey.extension<AppThemeExtension>()?.isRainbow,
        isFalse,
      );
      expect(
        rainbow.extension<AppThemeExtension>()?.isRainbow,
        isTrue,
      );
      expect(AppThemePalette.byId(AppThemeId.rainbow).name, '彩虹');
    });

    testWidgets('GoogleAiGlowContainer clips with BorderRadius 18 and toggles cleanly', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GoogleAiGlowContainer(
                isActive: true,
                borderRadius: 18.0,
                backgroundColor: Color(0xFF1E1F20),
                child: SizedBox(width: 300, height: 64),
              ),
            ),
          ),
        ),
      );

      final ClipRRect outerClip = tester.widget<ClipRRect>(find.byType(ClipRRect).first);
      expect(outerClip.borderRadius, BorderRadius.circular(18.0));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GoogleAiGlowContainer(
                isActive: false,
                borderRadius: 18.0,
                backgroundColor: Color(0xFF1E1F20),
                child: SizedBox(width: 300, height: 64),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    });

    testWidgets('BookListCard & BookGridCard progress bars follow theme progressIndicatorTheme', (WidgetTester tester) async {
      final Book book = Book(
        id: 'b1',
        title: '测试书籍',
        author: '测试作者',
        filePath: '/tmp/nonexistent_test.epub',
        chapters: <Chapter>[
          Chapter(index: 0, title: '第一章'),
          Chapter(index: 1, title: '第二章'),
        ],
      );
      const PlaybackProgress progress = PlaybackProgress(
        bookId: 'b1',
        chapterIndex: 0,
        sentenceIndex: 0,
      );

      final ThemeData darkGreyTheme = AppThemeBuilder.build(
        Brightness.dark,
        AppThemePalette.byId(AppThemeId.darkGrey),
      );

      await tester.pumpWidget(
        MaterialApp(
          themeMode: ThemeMode.dark,
          darkTheme: darkGreyTheme,
          home: Scaffold(
            body: Column(
              children: <Widget>[
                BookListCard(
                  book: book,
                  exists: true,
                  progress: progress,
                  onTap: () {},
                  onDelete: () {},
                ),
                SizedBox(
                  width: 200,
                  height: 280,
                  child: BookGridCard(
                    book: book,
                    exists: true,
                    progress: progress,
                    onTap: () {},
                    onDelete: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final List<LinearProgressIndicator> indicators = tester
          .widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .toList();
      expect(indicators.length, 2);
      for (final LinearProgressIndicator indicator in indicators) {
        expect(indicator.backgroundColor, const Color(0xFF2E3032));
        expect(indicator.valueColor?.value, const Color(0xFFC4C7C5));
      }
    });
  });
}
