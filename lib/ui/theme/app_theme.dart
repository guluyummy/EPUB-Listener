import 'package:material_ui/material_ui.dart';

/// 6 套独立界面配色枚举（顺序与设置页选择器一致，索引持久化至本地）。
enum AppThemeId {
  sage,
  qingdai,
  indigo,
  xuanmo,
  darkGrey,
  rainbow,
}

/// Material 3 主题配色方案配置。
class AppThemePalette {
  const AppThemePalette({
    required this.id,
    required this.name,
    required this.seedColor,
    required this.previewColor,
    this.isMonochrome = false,
    this.isRainbow = false,
  });

  final AppThemeId id;
  final String name;
  final Color seedColor;
  final Color previewColor;
  final bool isMonochrome;
  final bool isRainbow;

  static const List<AppThemePalette> presets = <AppThemePalette>[
    AppThemePalette(
      id: AppThemeId.sage,
      name: '鼠尾草',
      seedColor: Color(0xFF8FA396),
      previewColor: Color(0xFF8FA396),
    ),
    AppThemePalette(
      id: AppThemeId.qingdai,
      name: '青黛',
      seedColor: Color(0xFF72A49C),
      previewColor: Color(0xFF72A49C),
    ),
    AppThemePalette(
      id: AppThemeId.indigo,
      name: '靛蓝',
      seedColor: Color(0xFF7B9AF7),
      previewColor: Color(0xFF7B9AF7),
    ),
    AppThemePalette(
      id: AppThemeId.xuanmo,
      name: '玄墨',
      seedColor: Color(0xFF94A2AE),
      previewColor: Color(0xFF94A2AE),
    ),
    AppThemePalette(
      id: AppThemeId.darkGrey,
      name: '深灰',
      seedColor: Color(0xFF3A3D40),
      previewColor: Color(0xFF3A3D40),
      isMonochrome: true,
    ),
    AppThemePalette(
      id: AppThemeId.rainbow,
      name: '彩虹',
      seedColor: Color(0xFF3A3D40),
      previewColor: Color(0xFF3A3D40),
      isMonochrome: true,
      isRainbow: true,
    ),
  ];

  static AppThemePalette byId(AppThemeId id) => presets[id.index];

  static AppThemePalette byIndex(int index) {
    if (index < 0 || index >= presets.length) return presets.first;
    return presets[index];
  }
}

/// Material 3 动态主题生成器：
/// - 暗色模式下 6 套方案共用纯净中性炭灰骨架，关闭 M3 Surface Tint 自动染色；
/// - 鼠尾草 / 青黛 / 靛蓝 / 玄墨由各自 `seedColor` 驱动控件高亮；
/// - 深灰 / 彩虹采用纯中性黑白灰控件，仅彩虹模式在指定动态交互处激活 `GoogleAiGlowContainer`。
class AppThemeBuilder {
  AppThemeBuilder._();

  // 全局暗色中性骨架常量
  static const Color _darkScaffold = Color(0xFF131314);
  static const Color _darkNavBackground = Color(0xFF18191A);
  static const Color _darkSurfaceContainer = Color(0xFF1E1F20);
  static const Color _darkSurfaceContainerHigh = Color(0xFF28282C);
  static const Color _darkSurfaceContainerHighest = Color(0xFF333537);
  static const Color _darkOnSurface = Color(0xFFE3E3E3);
  static const Color _darkOnSurfaceVariant = Color(0xFF9AA0A6);
  static const Color _darkOutline = Color(0xFF8E9196);
  static const Color _darkOutlineVariant = Color(0xFF2E3032);

  static ThemeData build(Brightness brightness, AppThemePalette palette) {
    final bool isDark = brightness == Brightness.dark;
    final ColorScheme scheme =
        isDark ? _buildDarkScheme(palette) : _buildLightScheme(palette);

    final bool darkMono = isDark && palette.isMonochrome;
    final Color segmentedSelectedBg =
        darkMono ? const Color(0xFF333537) : scheme.secondaryContainer;
    final Color segmentedSelectedFg =
        darkMono ? _darkOnSurface : scheme.onSecondaryContainer;

    final Color navIndicatorColor =
        darkMono ? const Color(0xFF282A2C) : scheme.secondaryContainer;
    final Color navSelectedFg =
        darkMono ? _darkOnSurface : scheme.onSecondaryContainer;
    final Color navUnselectedFg =
        isDark ? _darkOnSurfaceVariant : scheme.onSurfaceVariant;

    final Color progressActiveColor =
        darkMono ? const Color(0xFFC4C7C5) : scheme.primary;
    final Color progressTrackColor =
        isDark ? _darkOutlineVariant : scheme.surfaceContainerHighest;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[
        AppThemeExtension(isRainbow: palette.isRainbow),
      ],
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      listTileTheme: ListTileThemeData(
        minLeadingWidth: 24,
        horizontalTitleGap: 16,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        titleTextStyle: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: 13,
          height: 1.35,
          color: scheme.onSurfaceVariant,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline, width: 1),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: const StadiumBorder()),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.selected)) {
              return isDark ? _darkOnSurface : scheme.onPrimary;
            }
            return isDark ? _darkOnSurfaceVariant : scheme.outline;
          },
        ),
        trackColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.selected)) {
              return isDark ? const Color(0xFF5A5D62) : scheme.primary;
            }
            return isDark
                ? const Color(0xFF282A2C)
                : scheme.surfaceContainerHighest;
          },
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: progressActiveColor,
        linearTrackColor: progressTrackColor,
      ),
      dividerTheme: const DividerThemeData(
        color: Colors.transparent,
        thickness: 0,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        elevation: 0,
        backgroundColor: isDark ? _darkNavBackground : scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: navIndicatorColor,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (Set<WidgetState> states) {
            final bool selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? navSelectedFg : navUnselectedFg,
            );
          },
        ),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
          (Set<WidgetState> states) {
            final bool selected = states.contains(WidgetState.selected);
            return IconThemeData(
              size: 24,
              color: selected ? navSelectedFg : navUnselectedFg,
            );
          },
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 40)),
          maximumSize:
              const WidgetStatePropertyAll<Size>(Size(double.infinity, 40)),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
          side: WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: scheme.outlineVariant),
          ),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.selected)) {
                return segmentedSelectedBg;
              }
              return null;
            },
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.selected)) {
                return segmentedSelectedFg;
              }
              return scheme.onSurface;
            },
          ),
        ),
      ),
    );
  }

  static ColorScheme _buildDarkScheme(AppThemePalette palette) {
    if (palette.isMonochrome) {
      return const ColorScheme.dark(
        primary: _darkOnSurface,
        onPrimary: _darkScaffold,
        primaryContainer: _darkSurfaceContainerHighest,
        onPrimaryContainer: _darkOnSurface,
        secondary: Color(0xFFC4C7C5),
        onSecondary: _darkScaffold,
        secondaryContainer: Color(0xFF282A2C),
        onSecondaryContainer: _darkOnSurface,
        tertiary: _darkOnSurface,
        onTertiary: _darkScaffold,
        surface: _darkScaffold,
        onSurface: _darkOnSurface,
        onSurfaceVariant: _darkOnSurfaceVariant,
        surfaceContainerLowest: Color(0xFF0E0E0F),
        surfaceContainerLow: _darkNavBackground,
        surfaceContainer: _darkSurfaceContainer,
        surfaceContainerHigh: _darkSurfaceContainerHigh,
        surfaceContainerHighest: _darkSurfaceContainerHighest,
        outline: _darkOutline,
        outlineVariant: _darkOutlineVariant,
        error: Color(0xFFF28B82),
        onError: _darkScaffold,
        errorContainer: Color(0xFF3B2222),
        onErrorContainer: Color(0xFFF2B8B5),
      );
    }

    final (
      Color primary,
      Color primaryContainer,
      Color onPrimaryContainer,
      Color secondaryContainer,
      Color onSecondaryContainer,
    ) paletteColors = switch (palette.id) {
      AppThemeId.sage => (
          const Color(0xFF9EB3A9),
          const Color(0xFF2D3833),
          const Color(0xFFD5E2DB),
          const Color(0xFF28322E),
          const Color(0xFFD5E2DB),
        ),
      AppThemeId.qingdai => (
          const Color(0xFF8BB8B2),
          const Color(0xFF253836),
          const Color(0xFFCFE3E0),
          const Color(0xFF223230),
          const Color(0xFFCFE3E0),
        ),
      AppThemeId.indigo => (
          const Color(0xFF93ACF5),
          const Color(0xFF28314A),
          const Color(0xFFD9E2FC),
          const Color(0xFF242B3F),
          const Color(0xFFD9E2FC),
        ),
      AppThemeId.xuanmo => (
          const Color(0xFFA0B0BE),
          const Color(0xFF2A323A),
          const Color(0xFFDCE3EA),
          const Color(0xFF262D34),
          const Color(0xFFDCE3EA),
        ),
      AppThemeId.darkGrey || AppThemeId.rainbow => (
          _darkOnSurface,
          _darkSurfaceContainerHighest,
          _darkOnSurface,
          const Color(0xFF282A2C),
          _darkOnSurface,
        ),
    };

    return ColorScheme.dark(
      primary: paletteColors.$1,
      onPrimary: _darkScaffold,
      primaryContainer: paletteColors.$2,
      onPrimaryContainer: paletteColors.$3,
      secondary: paletteColors.$1,
      onSecondary: _darkScaffold,
      secondaryContainer: paletteColors.$4,
      onSecondaryContainer: paletteColors.$5,
      tertiary: paletteColors.$1,
      onTertiary: _darkScaffold,
      surface: _darkScaffold,
      onSurface: _darkOnSurface,
      onSurfaceVariant: _darkOnSurfaceVariant,
      surfaceContainerLowest: const Color(0xFF0E0E0F),
      surfaceContainerLow: _darkNavBackground,
      surfaceContainer: _darkSurfaceContainer,
      surfaceContainerHigh: _darkSurfaceContainerHigh,
      surfaceContainerHighest: _darkSurfaceContainerHighest,
      outline: _darkOutline,
      outlineVariant: _darkOutlineVariant,
      error: const Color(0xFFF28B82),
      onError: _darkScaffold,
      errorContainer: const Color(0xFF3B2222),
      onErrorContainer: const Color(0xFFF2B8B5),
    );
  }

  static ColorScheme _buildLightScheme(AppThemePalette palette) {
    if (palette.isMonochrome) {
      return const ColorScheme.light(
        primary: Color(0xFF26282C),
        onPrimary: Color(0xFFFFFFFF),
        primaryContainer: Color(0xFFDFE3E8),
        onPrimaryContainer: Color(0xFF16181A),
        secondary: Color(0xFF555961),
        onSecondary: Color(0xFFFFFFFF),
        secondaryContainer: Color(0xFFE3E5E8),
        onSecondaryContainer: Color(0xFF16181A),
        tertiary: Color(0xFF3D4047),
        onTertiary: Color(0xFFFFFFFF),
        surface: Color(0xFFEEF0F2),
        onSurface: Color(0xFF16181A),
        onSurfaceVariant: Color(0xFF4E5259),
        surfaceContainerLowest: Color(0xFFFFFFFF),
        surfaceContainerLow: Color(0xFFF3F4F6),
        surfaceContainer: Color(0xFFF8F9FA),
        surfaceContainerHigh: Color(0xFFF0F2F5),
        surfaceContainerHighest: Color(0xFFDFE3E8),
        outline: Color(0xFF7A8089),
        outlineVariant: Color(0xFFD4D8DE),
      );
    }

    final ColorScheme seeded = ColorScheme.fromSeed(
      seedColor: palette.seedColor,
      brightness: Brightness.light,
    );
    return seeded.copyWith(
      surface: const Color(0xFFF3F4F6),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF6F7F9),
      surfaceContainer: const Color(0xFFFFFFFF),
      surfaceContainerHigh: const Color(0xFFF0F2F5),
      surfaceContainerHighest: const Color(0xFFE2E5E9),
      onSurface: const Color(0xFF16181A),
      onSurfaceVariant: const Color(0xFF4C5258),
    );
  }
}

/// 彩虹主题扩展：仅用于控制「迷你播放器朗读态」与「测试发音按钮发声态」的流光触发。
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  const AppThemeExtension({this.isRainbow = false});

  final bool isRainbow;

  @override
  AppThemeExtension copyWith({bool? isRainbow}) {
    return AppThemeExtension(isRainbow: isRainbow ?? this.isRainbow);
  }

  @override
  AppThemeExtension lerp(covariant AppThemeExtension? other, double t) {
    return other ?? this;
  }
}
