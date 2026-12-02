import 'package:material_ui/material_ui.dart';

/// Material 3 主题配色方案（种子色驱动整套 ColorScheme）。
class AppThemePalette {
  const AppThemePalette({
    required this.name,
    required this.lightSeed,
    required this.darkSeed,
    this.isNeutralGray = false,
    this.isSage = false,
    this.isRainbow = false,
  });

  final String name;
  final Color lightSeed;
  final Color darkSeed;
  final bool isNeutralGray;
  final bool isSage;
  final bool isRainbow;

  static const List<AppThemePalette> presets = <AppThemePalette>[
    AppThemePalette(
      name: '鼠尾草',
      lightSeed: Color(0xFF495751),
      darkSeed: Color(0xFF8DA399),
      isSage: true,
    ),
    AppThemePalette(
      name: '青黛',
      lightSeed: Color(0xFF4A6360),
      darkSeed: Color(0xFF7FA9A2),
    ),
    AppThemePalette(
      name: '靛蓝',
      lightSeed: Color(0xFF3B5BA9),
      darkSeed: Color(0xFF7B9EFF),
    ),
    AppThemePalette(
      name: '玄墨',
      lightSeed: Color(0xFF37474F),
      darkSeed: Color(0xFF90A4AE),
    ),
    AppThemePalette(
      name: '深灰',
      lightSeed: Color(0xFF3F3F3F),
      darkSeed: Color(0xFF272727),
      isNeutralGray: true,
    ),
    AppThemePalette(
      name: '🌈 彩虹',
      lightSeed: Color(0xFFEA4335),
      darkSeed: Color(0xFF34A853),
      isRainbow: true,
    ),
  ];

  static AppThemePalette byIndex(int index) {
    if (index < 0 || index >= presets.length) return presets.first;
    return presets[index];
  }
}

/// Material 3 动态主题生成器（支持鼠尾草浅色、深色阶梯与纯中性灰）。
class AppThemeBuilder {
  AppThemeBuilder._();

  static ThemeData build(Brightness brightness, AppThemePalette palette) {
    final ColorScheme base = palette.isSage
        ? _sageScheme(brightness)
        : (palette.isNeutralGray
            ? _neutralGrayScheme(brightness)
            : (palette.isRainbow
                ? _rainbowScheme(brightness)
                : ColorScheme.fromSeed(
                    seedColor: brightness == Brightness.dark
                        ? palette.darkSeed
                        : palette.lightSeed,
                    brightness: brightness,
                  )));
    // 为非鼠尾草/非纯灰主题统一强化明暗模式下的文字对比度与卡片阶梯可读性：
    // - 深色模式：Tone 6 (#111318) 底色 + #282A2F 卡片 + 高对比 #ECEEF2/#B9BEC6 文字；
    // - 浅色模式：柔和低眩光底色 + 亮一级卡片 + 深炭灰 #16181A/#4C5258 文字。
    final ColorScheme scheme;
    if (!palette.isNeutralGray && !palette.isSage && !palette.isRainbow) {
      if (brightness == Brightness.dark) {
        scheme = base.copyWith(
          surface: Color.lerp(base.surface, const Color(0xFF111318), 0.75),
          surfaceContainerLowest: const Color(0xFF0C0E13),
          surfaceContainerLow: Color.lerp(
              base.surfaceContainerLow, const Color(0xFF191B20), 0.65),
          surfaceContainer:
              Color.lerp(base.surfaceContainer, const Color(0xFF1D2024), 0.65),
          surfaceContainerHigh: Color.lerp(
              base.surfaceContainerHigh, const Color(0xFF282A2F), 0.65),
          surfaceContainerHighest: Color.lerp(
              base.surfaceContainerHighest, const Color(0xFF33353A), 0.65),
          onSurface: const Color(0xFFECEEF2),
          onSurfaceVariant: const Color(0xFFB9BEC6),
          onSecondaryContainer: const Color(0xFFF0F3F7),
        );
      } else {
        scheme = base.copyWith(
          surface: Color.lerp(
              base.surfaceContainerLow, const Color(0xFFEDF0F2), 0.5),
          surfaceContainer: Color.lerp(
              base.surfaceContainerLowest, const Color(0xFFF7F8F9), 0.4),
          surfaceContainerHigh: Color.lerp(
              base.surfaceContainerLowest, const Color(0xFFF7F8F9), 0.25),
          onSurface: const Color(0xFF16181A),
          onSurfaceVariant: const Color(0xFF4C5258),
          onSecondaryContainer: const Color(0xFF16181A),
        );
      }
    } else {
      scheme = base;
    }

    final bool rainbow = palette.isRainbow;
    final Color selectedFill =
        rainbow ? scheme.primary : scheme.secondaryContainer;
    final Color onSelectedFill =
        rainbow ? scheme.onPrimary : scheme.onSecondaryContainer;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[
        AppThemeExtension(isRainbow: palette.isRainbow),
      ],
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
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
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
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
          foregroundColor: palette.isSage && brightness == Brightness.light
              ? const Color(0xFF3E4A44)
              : scheme.onSurface,
          side: BorderSide(
            color: palette.isSage && brightness == Brightness.light
                ? const Color(0xFF727D78)
                : scheme.outline,
            width: 1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: const StadiumBorder()),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: Colors.transparent,
        thickness: 0,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: selectedFill,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (Set<WidgetState> states) {
            final bool selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            );
          },
        ),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
          (Set<WidgetState> states) {
            final bool selected = states.contains(WidgetState.selected);
            return IconThemeData(
              size: 24,
              color: selected
                  ? onSelectedFill
                  : scheme.onSurfaceVariant,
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
                return selectedFill;
              }
              return null;
            },
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.selected)) {
                return onSelectedFill;
              }
              return scheme.onSurface;
            },
          ),
        ),
      ),
    );
  }

  /// Android Pixel / Material Design 3 低饱和度鼠尾草灰绿主题。
  static ColorScheme _sageScheme(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const ColorScheme.dark(
        primary: Color(0xFF9EB3A9),
        onPrimary: Color(0xFF1A2621),
        primaryContainer: Color(0xFF33423C),
        onPrimaryContainer: Color(0xFFD5E4DC),
        secondary: Color(0xFF8E9B95),
        onSecondary: Color(0xFF1A221E),
        secondaryContainer: Color(0xFF2B3531),
        onSecondaryContainer: Color(0xFFDDE5E1),
        tertiary: Color(0xFFA5B5AE),
        onTertiary: Color(0xFF1B2420),
        surface: Color(0xFF111413),
        onSurface: Color(0xFFE3E7E5),
        onSurfaceVariant: Color(0xFF9AA5A0),
        surfaceContainerLowest: Color(0xFF0C0E0D),
        surfaceContainerLow: Color(0xFF181C1A),
        surfaceContainer: Color(0xFF1D2220),
        surfaceContainerHigh: Color(0xFF252B28),
        surfaceContainerHighest: Color(0xFF313835),
        outline: Color(0xFF727D78),
        outlineVariant: Color(0xFF323A36),
      );
    }
    return const ColorScheme.light(
      primary: Color(0xFF495751),
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFDEE5E1),
      onPrimaryContainer: Color(0xFF191C1B),
      secondary: Color(0xFF55605B),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFDEE5E1),
      onSecondaryContainer: Color(0xFF191C1B),
      tertiary: Color(0xFF3E4A44),
      onTertiary: Color(0xFFFFFFFF),
      surface: Color(0xFFEAEEEC),
      onSurface: Color(0xFF191C1B),
      onSurfaceVariant: Color(0xFF55605B),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF0F3F1),
      surfaceContainer: Color(0xFFF5F7F6),
      surfaceContainerHigh: Color(0xFFF5F7F6),
      surfaceContainerHighest: Color(0xFFDEE5E1),
      outline: Color(0xFF727D78),
      outlineVariant: Color(0xFFD2DAD6),
    );
  }

  /// 纯中性灰主题（仿 YouTube 深色/浅色中性灰层级，强化高亮与字色对比）。
  static ColorScheme _neutralGrayScheme(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const ColorScheme.dark(
        primary: Color(0xFFF1F2F4),
        onPrimary: Color(0xFF111318),
        primaryContainer: Color(0xFF34373E),
        onPrimaryContainer: Color(0xFFF4F5F7),
        secondary: Color(0xFFB8BCC4),
        onSecondary: Color(0xFF111318),
        secondaryContainer: Color(0xFF383B42),
        onSecondaryContainer: Color(0xFFF4F5F7),
        tertiary: Color(0xFFD0D3DA),
        onTertiary: Color(0xFF111318),
        surface: Color(0xFF0F0F0F),
        onSurface: Color(0xFFF1F2F4),
        onSurfaceVariant: Color(0xFFB8BCC4),
        surfaceContainerLowest: Color(0xFF0A0A0A),
        surfaceContainerLow: Color(0xFF181818),
        surfaceContainer: Color(0xFF212121),
        surfaceContainerHigh: Color(0xFF272727),
        surfaceContainerHighest: Color(0xFF3A3A3A),
        outline: Color(0xFF636873),
        outlineVariant: Color(0xFF32353C),
      );
    }
    return const ColorScheme.light(
      primary: Color(0xFF26282C),
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFDFE3E8),
      onPrimaryContainer: Color(0xFF16181A),
      secondary: Color(0xFF555961),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFDFE3E8),
      onSecondaryContainer: Color(0xFF16181A),
      tertiary: Color(0xFF3D4047),
      onTertiary: Color(0xFFFFFFFF),
      surface: Color(0xFFEEF0F2),
      onSurface: Color(0xFF16181A),
      onSurfaceVariant: Color(0xFF4E5259),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF3F4F6),
      surfaceContainer: Color(0xFFF8F9FA),
      surfaceContainerHigh: Color(0xFFF8F9FA),
      surfaceContainerHighest: Color(0xFFDFE3E8),
      outline: Color(0xFF7A8089),
      outlineVariant: Color(0xFFD4D8DE),
    );
  }

  /// 彩虹主题：深灰基底 + 白字 + 玄墨/暖杏黄/珊瑚红点缀；不再使用靛蓝与绿色。
  static ColorScheme _rainbowScheme(Brightness brightness) {
    // 彩虹模式：直接使用深灰主题的配色
    // 只是视觉上添加彩虹边框效果，配色完全一致
    return _neutralGrayScheme(brightness);
  }
}

/// 彩虹主题扩展：组件通过 Theme.of(context).extension<AppThemeExtension>() 读取状态，
/// 不依赖应用状态索引。边框相关常量集中在此处。
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  const AppThemeExtension({this.isRainbow = false});

  final bool isRainbow;

  // 彩虹模式的中性控件配色：使用深灰主题的颜色
  static const Color neutralControlFill = Color(0xFF272727);  // 深灰 surfaceContainerHigh
  static const Color neutralControlForeground = Color(0xFFF1F2F4);  // 深灰 onSurface
  static const double rainbowFlowBorderWidth = 1.6;
  static const double rainbowFlowGlowSubtle = 0.12;
  static const double rainbowFlowGlowStandard = 0.25;
  static const double rainbowFlowGlowEmphasized = 0.4;
  static const Duration rainbowFlowAnimationDuration = Duration(milliseconds: 3600);
  /// 彩虹流动效果的颜色列表
  ///
  /// 柔和色系，均匀分布，减少黄色占比
  /// 颜色顺序：红 → 橙 → 黄 → 绿 → 青 → 蓝 → 紫 → 粉
  static const List<Color> rainbowFlowColors = <Color>[
    Color(0xFFEF5350), // 红 Material Red 400
    Color(0xFFFF7043), // 橙 Material Deep Orange 400
    Color(0xFFFFCA28), // 黄 Material Amber 400（减少黄色）
    Color(0xFF66BB6A), // 绿 Material Green 400
    Color(0xFF26C6DA), // 青 Material Cyan 400
    Color(0xFF42A5F5), // 蓝 Material Blue 400
    Color(0xFF7E57C2), // 紫 Material Deep Purple 400
    Color(0xFFEC407A), // 粉 Material Pink 400
  ];

  @override
  AppThemeExtension copyWith({bool? isRainbow}) {
    return AppThemeExtension(isRainbow: isRainbow ?? this.isRainbow);
  }

  @override
  AppThemeExtension lerp(covariant AppThemeExtension? other, double t) {
    // bool 无法插值，主题切换时直接取目标值。
    return other ?? this;
  }
}
