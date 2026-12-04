import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

/// 支持行内公式（`$...$` / `\(...\)`）与块级公式（`$$...$$` / `\[...\]`）的文本组件。
///
/// - 纯文本（无公式定界符）直接走原生 [Text]，零额外开销；
/// - 行内公式通过 [Text.rich] + [WidgetSpan] 混排，字号与高亮颜色随正文同步；
/// - 块级公式居中展示，超长时支持水平滚动，非法 LaTeX 自动回退为普通文本。
class FormulaText extends StatelessWidget {
  const FormulaText(
    this.text, {
    super.key,
    required this.style,
  });

  final String text;
  final TextStyle style;

  static final RegExp _tokenPattern = RegExp(
    r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\$([^\$]+?)\$|\\\(([\s\S]+?)\\\)',
  );

  @override
  Widget build(BuildContext context) {
    // 绝大多数小说正文不含公式定界符，直接走原生 Text 跳过正则扫描与列表分配。
    if (!text.contains(r'$') && !text.contains(r'\')) {
      return Text(text, style: style);
    }
    final List<RegExpMatch> matches = _tokenPattern.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: style);
    }

    final List<Widget> blocks = <Widget>[];
    final List<InlineSpan> inlineBuffer = <InlineSpan>[];
    int cursor = 0;

    void flushInline() {
      if (inlineBuffer.isEmpty) return;
      blocks.add(
        Text.rich(
          TextSpan(style: style, children: List<InlineSpan>.of(inlineBuffer)),
        ),
      );
      inlineBuffer.clear();
    }

    for (final RegExpMatch m in matches) {
      if (m.start > cursor) {
        inlineBuffer.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final String? blockTex = m.group(1) ?? m.group(2);
      final String? inlineTex = m.group(3) ?? m.group(4);
      final String rawMatch = m.group(0) ?? '';

      if (blockTex != null) {
        flushInline();
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _buildMath(
                  blockTex.trim(),
                  rawMatch,
                  MathStyle.display,
                ),
              ),
            ),
          ),
        );
      } else if (inlineTex != null) {
        inlineBuffer.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _buildMath(
              inlineTex.trim(),
              rawMatch,
              MathStyle.text,
            ),
          ),
        );
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      inlineBuffer.add(TextSpan(text: text.substring(cursor)));
    }
    flushInline();

    if (blocks.length == 1) return blocks.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );
  }

  Widget _buildMath(String tex, String fallbackText, MathStyle mathStyle) {
    return Math.tex(
      tex,
      mathStyle: mathStyle,
      textStyle: style,
      onErrorFallback: (_) => Text(fallbackText, style: style),
    );
  }
}
