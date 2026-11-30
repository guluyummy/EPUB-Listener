import 'package:epub_listener/utils/formula_speech_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FormulaSpeechConverter', () {
    test('不含公式的纯文本原样透传（保证缓存键兼容）', () {
      const String plain = '今天天气真不错，我们一起去公园散步吧。';
      final String spoken = FormulaSpeechConverter.toSpokenText(plain);
      expect(identical(spoken, plain), isTrue);
    });

    test('正确转换分式、乘除与等号', () {
      const String input = r'速度公式为 $v = \frac{s}{t}$，总路程为 $a \times b \div c$。';
      final String spoken = FormulaSpeechConverter.toSpokenText(input);
      expect(spoken, contains('v 等于 t分之s'));
      expect(spoken, contains('a 乘以 b 除以 c'));
      expect(spoken, isNot(contains(r'\frac')));
      expect(spoken, isNot(contains(r'$')));
    });

    test('正确转换平方、立方、任意次幂与根号', () {
      const String input = r'勾股定理 $a^2 + b^2 = c^2$，以及 $\sqrt{x}$ 和 $y^{n}$。';
      final String spoken = FormulaSpeechConverter.toSpokenText(input);
      expect(spoken, contains('a的平方加 b的平方等于 c的平方'));
      expect(spoken, contains('根号x'));
      expect(spoken, contains('y的n次方'));
    });

    test('支持求和、百分数与块级公式转换', () {
      const String input = r'增长率为 $15\%$，总和为 $$\sum x_i$$。';
      final String spoken = FormulaSpeechConverter.toSpokenText(input);
      expect(spoken, contains('百分之15'));
      expect(spoken, contains('求和'));
      expect(spoken, isNot(contains(r'$$')));
    });

    test('非法或未知 LaTeX 命令兜底清洗反斜杠与花括号', () {
      const String input = r'未知命令 $\unknowncmd{abc} + \text{hello}$。';
      final String spoken = FormulaSpeechConverter.toSpokenText(input);
      expect(spoken, isNot(contains(r'\')));
      expect(spoken, isNot(contains('{')));
      expect(spoken, isNot(contains('}')));
      expect(spoken, contains('abc'));
      expect(spoken, contains('hello'));
    });
  });
}
