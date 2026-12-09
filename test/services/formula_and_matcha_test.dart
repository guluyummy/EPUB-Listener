import 'package:epub_listener/models/kokoro_model_config.dart';
import 'package:epub_listener/services/text_processing.dart';
import 'package:epub_listener/ui/widgets/formula_text.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('bundled Matcha asset directory contains all required files', () {
    expect(KokoroModelConfig.isMatchaReady('assets/models/matcha'), isTrue);
  });

  test('TextCleaner preserves angle brackets and brackets inside formulas', () {
    const String raw =
        r'当 $a < b$ 且 $c > d$ 时，立方根为 $\sqrt[3]{x}$。普通脚注[1]应被清理。';
    final String cleaned = TextCleaner.clean(raw);
    expect(cleaned, contains(r'$a < b$'));
    expect(cleaned, contains(r'$c > d$'));
    expect(cleaned, contains(r'$\sqrt[3]{x}$'));
    expect(cleaned, isNot(contains('[1]')));
  });

  test('SentenceSplitter never splits inside display or inline formulas', () {
    const String longFormula =
        r'$$\sum_{i=1}^{n} (x_i - \bar{x})^2 + \int_{0}^{\infty} e^{-t} dt + \frac{a_1 + a_2 + a_3 + a_4 + a_5}{b_1 + b_2 + b_3 + b_4 + b_5} = 1$$';
    const SentenceSplitter splitter = SentenceSplitter(
      minLength: 20,
      softSplitLength: 80,
      maxLength: 105,
    );
    final List<String> out = splitter.split('推导如下：$longFormula。结束。');
    expect(
      out.any((String s) => s.contains(longFormula)),
      isTrue,
      reason: '长块级公式必须保持定界符完整，不能被硬切截断',
    );
  });

  testWidgets('FormulaText renders inline and Unicode display formulas via Math',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              FormulaText(
                r'质能方程 $E = mc^2$ 成立。',
                style: TextStyle(fontSize: 16),
              ),
              FormulaText(
                '不等式 \$\$α − β ≤ γ\$\$ 成立。',
                style: TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(Math), findsNWidgets(2));
  });
}
