import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class GoogleAiGlowContainer extends StatefulWidget {
  final Widget child;
  final bool isActive;
  final double borderRadius;
  final Color backgroundColor;

  const GoogleAiGlowContainer({
    super.key,
    required this.child,
    this.isActive = false,
    this.borderRadius = 18.0,
    this.backgroundColor = const Color(0xFF1E1F20),
  });

  @override
  State<GoogleAiGlowContainer> createState() => _GoogleAiGlowContainerState();
}

class _GoogleAiGlowContainerState extends State<GoogleAiGlowContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4500),
    );
    if (widget.isActive) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant GoogleAiGlowContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isActive && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Stack(
        children: [
          // 1. 底层：卡片深色实心背景 + 默认极淡静态边框
          Container(
            decoration: BoxDecoration(
              color: widget.backgroundColor,
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(color: const Color(0xFF2E3032), width: 1.0),
            ),
            child: widget.child,
          ),

          // 2. 顶层（不拦截点击）：内向柔光 + 锐利局部弧段，外溢部分已被外层 ClipRRect 裁掉
          Positioned.fill(
            child: IgnorePointer(
              child: widget.isActive
                  ? RepaintBoundary(
                      child: CustomPaint(
                        painter: _AiArcBorderPainter(
                          animation: _controller,
                          borderRadius: widget.borderRadius,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _AiArcBorderPainter extends CustomPainter {
  final Animation<double> animation;
  final double borderRadius;

  _AiArcBorderPainter({required this.animation, required this.borderRadius})
      : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1.0),
      Radius.circular(borderRadius - 1.0),
    );

    // 用正方形区域创建 Shader，避免在扁长矩形上弧段被拉伸变形
    final shaderRect = Rect.fromCircle(
      center: rect.center,
      radius: rect.longestSide / 2,
    );

    // 核心：只占 45% 周长的局部流星弧段，首尾平滑过渡到完全透明
    final gradient = SweepGradient(
      colors: const [
        Colors.transparent,
        Color(0xFF4285F4), // Google 蓝
        Color(0xFF34A853), // Google 绿
        Color(0xFFFBBC05), // Google 黄
        Color(0xFFEA4335), // Google 红
        Colors.transparent,
        Colors.transparent,
      ],
      stops: const [0.0, 0.08, 0.20, 0.32, 0.42, 0.52, 1.0],
      transform: GradientRotation(animation.value * 2 * math.pi),
    );

    final shader = gradient.createShader(shaderRect);

    // 第一层：高斯模糊内向渗透柔光
    final glowPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10.0);
    canvas.drawRRect(rrect, glowPaint);

    // 第二层：锐利细腻的 2px 流光主线
    final sharpPaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRRect(rrect, sharpPaint);
  }

  @override
  bool shouldRepaint(covariant _AiArcBorderPainter oldDelegate) {
    return oldDelegate.animation != animation ||
        oldDelegate.borderRadius != borderRadius;
  }
}
