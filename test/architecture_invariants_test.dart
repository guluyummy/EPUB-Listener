import 'dart:io';

import 'package:epub_listener/ui/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 可执行架构与视觉不变量测试：
/// 将原先散落在多份 Markdown 规范/维护报告中的可验证约束转化为自动化测试。
void main() {
  group('Theme & Material 3 Dark Skeleton Invariants', () {
    test('AppThemeId enum and AppThemePalette.presets stay in 1:1 sync', () {
      expect(AppThemePalette.presets.length, AppThemeId.values.length);
      for (int i = 0; i < AppThemeId.values.length; i++) {
        expect(AppThemePalette.presets[i].id, AppThemeId.values[i]);
        // 配色标签必须为纯文本，不含 emoji，保证基线对齐
        expect(AppThemePalette.presets[i].name.contains('🌈'), isFalse);
      }
    });

    test('Every dark theme preserves neutral charcoal skeleton and transparent surfaceTint', () {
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

        expect(dark.appBarTheme.surfaceTintColor, Colors.transparent);
        expect(dark.cardTheme.surfaceTintColor, Colors.transparent);
        expect(dark.navigationBarTheme.surfaceTintColor, Colors.transparent);
        expect(dark.dialogTheme.surfaceTintColor, Colors.transparent);
        expect(dark.bottomSheetTheme.surfaceTintColor, Colors.transparent);

        // 所有暗色配色开关统一为柔和中性灰
        expect(
          dark.switchTheme.trackColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFF5A5D62),
        );
        expect(
          dark.switchTheme.thumbColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFFE3E3E3),
        );
      }
    });

    test('DarkGrey and Rainbow themes remain strictly monochrome for static controls', () {
      for (final AppThemeId id in <AppThemeId>[
        AppThemeId.darkGrey,
        AppThemeId.rainbow,
      ]) {
        final ThemeData dark =
            AppThemeBuilder.build(Brightness.dark, AppThemePalette.byId(id));
        expect(dark.navigationBarTheme.indicatorColor, const Color(0xFF282A2C));
        expect(
          dark.navigationBarTheme.iconTheme
              ?.resolve(<WidgetState>{WidgetState.selected})?.color,
          const Color(0xFFE3E3E3),
        );
        expect(
          dark.segmentedButtonTheme.style?.backgroundColor
              ?.resolve(<WidgetState>{WidgetState.selected}),
          const Color(0xFF333537),
        );
        expect(dark.progressIndicatorTheme.color, const Color(0xFFC4C7C5));
      }
    });
  });

  group('Source-Level Architecture Invariants', () {
    Iterable<File> dartFilesUnder(String dirPath) sync* {
      final Directory dir = Directory(dirPath);
      if (!dir.existsSync()) return;
      for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            !entity.path.split('/').last.startsWith('._')) {
          yield entity;
        }
      }
    }

    test('GoogleAiGlowContainer is only used in mini_player_bar.dart and settings_page.dart', () {
      const Set<String> allowed = <String>{
        'mini_player_bar.dart',
        'settings_page.dart',
      };
      for (final File file in dartFilesUnder('lib/ui')) {
        final String content = file.readAsStringSync();
        if (content.contains('GoogleAiGlowContainer(')) {
          final String name = file.path.split('/').last;
          expect(
            allowed.contains(name),
            isTrue,
            reason: 'GoogleAiGlowContainer must not be instantiated in ${file.path}',
          );
        }
      }
    });

    test('No deleted legacy rainbow/energy classes or hardcoded blue overrides remain in lib/ui', () {
      const List<String> forbiddenTokens = <String>[
        'EnergyColors',
        'EnergyFlowController',
        'RainbowFlowEffect',
        'MeteorArcBorder',
        'NavTabEnergyGlow',
        'PlayButtonEnergyGlow',
        'TestButtonEnergyGlow',
        '0xFF242E3B',
        '0xFF8AB4F8',
      ];
      for (final File file in dartFilesUnder('lib/ui')) {
        final String content = file.readAsStringSync();
        for (final String token in forbiddenTokens) {
          expect(
            content.contains(token),
            isFalse,
            reason: 'Forbidden legacy token "$token" found in ${file.path}',
          );
        }
      }
    });

    test('Removed PDF parser stays deleted', () {
      expect(File('lib/services/pdf_book_parser.dart').existsSync(), isFalse);
    });
  });
}
