import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:epub_listener/ui/theme/app_theme.dart';

void main() {
  group('AppThemePalette', () {
    test('预设配色数量包含彩虹', () {
      expect(AppThemePalette.presets.length, 6);
      expect(AppThemePalette.presets.last.name, '🌈 彩虹');
      expect(AppThemePalette.presets.last.isRainbow, true);
    });

    test('byIndex 边界处理', () {
      expect(AppThemePalette.byIndex(-1).name, '鼠尾草');
      expect(AppThemePalette.byIndex(0).name, '鼠尾草');
      expect(AppThemePalette.byIndex(5).name, '🌈 彩虹');
      expect(AppThemePalette.byIndex(99).name, '鼠尾草');
    });
  });

  group('AppThemeBuilder', () {
    test('鼠尾草深色模式对比度优化', () {
      final ThemeData theme =
          AppThemeBuilder.build(Brightness.dark, AppThemePalette.presets[0]);
      final ColorScheme scheme = theme.colorScheme;

      // 深色模式 surface 应提亮到 #161C19 而非之前的 #111413
      expect(scheme.surface, const Color(0xFF161C19));
      // onSurface 应更亮更对比
      expect(scheme.onSurface, const Color(0xFFE8ECE9));
    });

    test('鼠尾草浅色模式保持不变', () {
      final ThemeData theme =
          AppThemeBuilder.build(Brightness.light, AppThemePalette.presets[0]);
      final ColorScheme scheme = theme.colorScheme;

      expect(scheme.primary, const Color(0xFF495751));
      expect(scheme.surface, const Color(0xFFEAEEEC));
    });

    test('彩虹主题生成不抛异常', () {
      final AppThemePalette rainbow = AppThemePalette.presets.last;
      expect(
        () => AppThemeBuilder.build(Brightness.light, rainbow),
        returnsNormally,
      );
      expect(
        () => AppThemeBuilder.build(Brightness.dark, rainbow),
        returnsNormally,
      );
    });

    test('彩虹主题使用谷歌四色语义化分工', () {
      final AppThemePalette rainbow = AppThemePalette.presets.last;
      final ColorScheme light =
          AppThemeBuilder.build(Brightness.light, rainbow).colorScheme;
      final ColorScheme dark =
          AppThemeBuilder.build(Brightness.dark, rainbow).colorScheme;

      // 主交互色（柔蓝）与状态成功色（薄荷绿）明显不同
      expect(light.primary, isNot(light.secondary));
      expect(dark.primary, isNot(dark.secondary));
      // 轻量点缀色（暖杏黄）不同于前两者
      expect(light.tertiary, isNot(light.primary));
      expect(light.tertiary, isNot(light.secondary));
      // 深色模式保持纯净基底
      expect(dark.surface, const Color(0xFF121316));
      expect(dark.surfaceContainerHigh, const Color(0xFF1E1F23));
      // 文字对比度清晰
      expect(dark.onSurface, isNot(dark.surface));
    });
  });
}
