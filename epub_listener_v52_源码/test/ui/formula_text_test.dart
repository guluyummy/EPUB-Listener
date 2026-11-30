import 'package:epub_listener/ui/widgets/formula_text.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('FormulaText', () {
    testWidgets('含行内与块级公式的句子正常渲染不报错', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FormulaText(
              r'行内公式 $E = mc^2$ 与块级公式 $$\frac{a}{b}$$ 测试。',
              style: TextStyle(fontSize: 16, color: Colors.black),
            ),
          ),
        ),
      );
      expect(find.byType(Math), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('遇到非法 LaTeX 语法时优雅回退为普通文本不崩溃', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FormulaText(
              r'坏公式 $\frac{1}{2$ 结束。',
              style: TextStyle(fontSize: 16, color: Colors.black),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining(r'\frac{1}{2$'), findsOneWidget);
    });
  });
}
