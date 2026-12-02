import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// 全局唯一的彩虹动画时钟：所有彩虹边框共用一个 AnimationController，
/// 避免每个卡片各自起 ticker 造成掉帧。
class RainbowFlowController extends StatefulWidget {
  const RainbowFlowController({
    super.key,
    required this.child,
    this.duration = AppThemeExtension.rainbowFlowAnimationDuration,
  });

  final Widget child;
  final Duration duration;

  @override
  State<RainbowFlowController> createState() => _RainbowFlowControllerState();
}

class _RainbowFlowControllerState extends State<RainbowFlowController>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _RainbowFlowScope(animation: _controller, child: widget.child);
  }
}

class _RainbowFlowScope extends InheritedWidget {
  const _RainbowFlowScope({
    required this.animation,
    required super.child,
  });

  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_RainbowFlowScope>()
        ?.animation;
  }

  @override
  bool updateShouldNotify(covariant _RainbowFlowScope oldWidget) {
    return oldWidget.animation != animation;
  }
}

/// 彩虹流动边框：外框几何固定，只让渐变色沿边框流动。
///
/// 视觉结构见 `/Volumes/external/experience/RAINBOW_BORDER_GUIDE.md`：
/// RainbowFlowEffect（边框/柔光） └── Material / Button（填充、内容、交互）。
class RainbowFlowEffect extends StatelessWidget {
  const RainbowFlowEffect({
    super.key,
    required this.child,
    this.enabled = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.glowOpacity = AppThemeExtension.rainbowFlowGlowStandard,
    this.borderWidth = AppThemeExtension.rainbowFlowBorderWidth,
  });

  final Widget child;
  final bool enabled;
  final BorderRadius borderRadius;
  final double glowOpacity;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final Animation<double>? animation = _RainbowFlowScope.maybeOf(context);
    if (animation == null) return child;

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (BuildContext context, Widget? child) {
        return CustomPaint(
          foregroundPainter: _RainbowBorderPainter(
            progress: animation.value,
            borderRadius: borderRadius,
            borderWidth: borderWidth,
            glowOpacity: glowOpacity,
          ),
          child: child,
        );
      },
    );
  }
}

class _RainbowBorderPainter extends CustomPainter {
  const _RainbowBorderPainter({
    required this.progress,
    required this.borderRadius,
    required this.borderWidth,
    required this.glowOpacity,
  });

  final double progress;
  final BorderRadius borderRadius;
  final double borderWidth;
  final double glowOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect outer = borderRadius.toRRect(Offset.zero & size);
    final Rect bounds = outer.outerRect;

    // 计算旋转角度：从顶部开始，顺时针旋转
    final double angle = -math.pi / 2 + progress * math.pi * 2;

    // 获取颜色列表（不包含首尾重复）
    const List<Color> colors = AppThemeExtension.rainbowFlowColors;
    final List<Color> glowColors = colors
        .map((Color color) => color.withValues(alpha: glowOpacity))
        .toList(growable: false);

    // 使用 TileMode.repeated 自动循环，不需要重复首尾颜色
    final SweepGradient borderGradient = SweepGradient(
      center: Alignment.center,
      startAngle: angle,
      endAngle: angle + math.pi * 2,
      colors: colors,
      tileMode: TileMode.repeated,
    );

    final SweepGradient glowGradient = SweepGradient(
      center: Alignment.center,
      startAngle: angle,
      endAngle: angle + math.pi * 2,
      colors: glowColors,
      tileMode: TileMode.repeated,
    );

    final Paint glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth * 2.5
      ..shader = glowGradient.createShader(bounds)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, borderWidth);

    final Paint borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..shader = borderGradient.createShader(bounds);

    final RRect strokeRect = outer.deflate(borderWidth / 2);
    canvas.drawRRect(strokeRect, glowPaint);
    canvas.drawRRect(strokeRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _RainbowBorderPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.glowOpacity != glowOpacity;
  }

  @override
  bool shouldRebuildSemantics(covariant _RainbowBorderPainter oldDelegate) {
    return false;
  }
}

/// 彩虹渐变图标：仅在彩虹主题下把图标染成彩虹色，普通主题保持原样。
class RainbowIcon extends StatelessWidget {
  const RainbowIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.enabled = false,
  });

  final IconData icon;
  final double size;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return Icon(
        icon,
        size: size,
        color: Theme.of(context).iconTheme.color,
      );
    }
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (Rect bounds) => const SweepGradient(
        colors: AppThemeExtension.rainbowFlowColors,
      ).createShader(bounds),
      child: Icon(icon, size: size, color: Colors.white),
    );
  }
}

/// 按当前主题是否为彩虹模式，给控件套上流动彩虹边框；普通主题原样返回 child。
Widget maybeRainbowBorder(
  BuildContext context,
  Widget child, {
  BorderRadius borderRadius = const BorderRadius.all(Radius.circular(24)),
  double glowOpacity = AppThemeExtension.rainbowFlowGlowStandard,
}) {
  final bool enabled =
      Theme.of(context).extension<AppThemeExtension>()?.isRainbow ?? false;
  return RainbowFlowEffect(
    enabled: enabled,
    borderRadius: borderRadius,
    glowOpacity: glowOpacity,
    child: child,
  );
}
