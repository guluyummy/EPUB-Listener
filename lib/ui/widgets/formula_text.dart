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
    final String normalized = normalizeTex(tex);
    return Math.tex(
      normalized,
      mathStyle: mathStyle,
      textStyle: style,
      onErrorFallback: (_) {
        final String relaxed = _relaxTex(normalized);
        if (relaxed != normalized && relaxed.isNotEmpty) {
          return Math.tex(
            relaxed,
            mathStyle: mathStyle,
            textStyle: style,
            onErrorFallback: (_) => Text(fallbackText, style: style),
          );
        }
        return Text(fallbackText, style: style);
      },
    );
  }

  /// 将 MathML/EPUB 中常见的 Unicode 数学符号与 KaTeX 不支持的宏规范化为
  /// `flutter_math_fork` 可解析的 LaTeX。
  @visibleForTesting
  static String normalizeTex(String raw) {
    String s = raw.trim();
    if (s.isEmpty) return s;

    // 去除仅用于排版编号/标签的宏。
    s = s.replaceAll(RegExp(r'\\(?:tag|label)\*?\{[^}]*\}'), '');
    s = s.replaceAll(RegExp(r'\\(?:nonumber|notag)\b'), '');
    // flutter_math_fork 支持 aligned 而不支持 align/align*/equation/eqnarray。
    s = s.replaceAll(
      RegExp(r'\\begin\{(?:align\*?|equation\*?|eqnarray\*?|gather\*?)\}'),
      r'\begin{aligned}',
    );
    s = s.replaceAll(
      RegExp(r'\\end\{(?:align\*?|equation\*?|eqnarray\*?|gather\*?)\}'),
      r'\end{aligned}',
    );

    final StringBuffer out = StringBuffer();
    for (final int rune in s.runes) {
      final String ch = String.fromCharCode(rune);
      final String? mapped = _unicodeToTex[ch];
      if (mapped != null) {
        out.write(mapped);
      } else {
        out.write(ch);
      }
    }
    s = out.toString();

    // 若公式中含有裸汉字（非 \text{...} 包裹），自动用 \text{...} 包裹。
    if (_cjkPattern.hasMatch(s) && !s.contains(r'\text{')) {
      s = s.replaceAllMapped(
        _cjkRunPattern,
        (Match m) => '\\text{${m.group(0)}}',
      );
    }

    return s.trim();
  }

  static String _relaxTex(String tex) {
    return tex
        .replaceAll(RegExp(r'\\(?:displaystyle|textstyle|limits|nolimits)\b'), '')
        .replaceAll(RegExp(r'\\(?:left|right)(?=\s*[\(\)\[\]\{\}\|\.])'), '')
        .trim();
  }

  static final RegExp _cjkPattern = RegExp(r'[\u4E00-\u9FFF]');
  static final RegExp _cjkRunPattern = RegExp(r'[\u4E00-\u9FFF]+');

  static const Map<String, String> _unicodeToTex = <String, String>{
    '−': '-',
    '–': '-',
    '×': r' \times ',
    '÷': r' \div ',
    '±': r' \pm ',
    '∓': r' \mp ',
    '·': r' \cdot ',
    '≤': r' \le ',
    '≥': r' \ge ',
    '≠': r' \ne ',
    '≈': r' \approx ',
    '≡': r' \equiv ',
    '∞': r' \infty ',
    '∑': r' \sum ',
    '∏': r' \prod ',
    '∫': r' \int ',
    '∂': r' \partial ',
    '∇': r' \nabla ',
    '→': r' \to ',
    '←': r' \leftarrow ',
    '⇒': r' \Rightarrow ',
    '⇔': r' \Leftrightarrow ',
    '∈': r' \in ',
    '∉': r' \notin ',
    '⊂': r' \subset ',
    '⊆': r' \subseteq ',
    '∪': r' \cup ',
    '∩': r' \cap ',
    '∀': r' \forall ',
    '∃': r' \exists ',
    '…': r' \dots ',
    'α': r' \alpha ',
    'β': r' \beta ',
    'γ': r' \gamma ',
    'δ': r' \delta ',
    'ε': r' \varepsilon ',
    'ϵ': r' \epsilon ',
    'ζ': r' \zeta ',
    'η': r' \eta ',
    'θ': r' \theta ',
    'ι': r' \iota ',
    'κ': r' \kappa ',
    'λ': r' \lambda ',
    'μ': r' \mu ',
    'ν': r' \nu ',
    'ξ': r' \xi ',
    'π': r' \pi ',
    'ρ': r' \rho ',
    'σ': r' \sigma ',
    'τ': r' \tau ',
    'υ': r' \upsilon ',
    'φ': r' \varphi ',
    'ϕ': r' \phi ',
    'χ': r' \chi ',
    'ψ': r' \psi ',
    'ω': r' \omega ',
    'Γ': r' \Gamma ',
    'Δ': r' \Delta ',
    'Θ': r' \Theta ',
    'Λ': r' \Lambda ',
    'Ξ': r' \Xi ',
    'Π': r' \Pi ',
    'Σ': r' \Sigma ',
    'Φ': r' \Phi ',
    'Ψ': r' \Psi ',
    'Ω': r' \Omega ',
  };
}
