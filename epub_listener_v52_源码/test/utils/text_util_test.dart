import 'package:epub_listener/utils/text_util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TextUtil.hasReadableContent', () {
    test('空白与空串判为无效', () {
      expect(TextUtil.hasReadableContent(''), isFalse);
      expect(TextUtil.hasReadableContent('   '), isFalse);
      expect(TextUtil.hasReadableContent('\n\t'), isFalse);
      expect(TextUtil.hasReadableContent('\u00A0\u3000'), isFalse);
    });

    test('纯标点 / 符号判为无效', () {
      expect(TextUtil.hasReadableContent('……'), isFalse);
      expect(TextUtil.hasReadableContent('——'), isFalse);
      expect(TextUtil.hasReadableContent('***'), isFalse);
      expect(TextUtil.hasReadableContent('！！！？？'), isFalse);
      expect(TextUtil.hasReadableContent('「」（）、；：'), isFalse);
      expect(TextUtil.hasReadableContent('😀😀😀'), isFalse);
      expect(TextUtil.hasReadableContent('·•—–'), isFalse);
    });

    test('汉字 / 数字 / 字母判为有效', () {
      expect(TextUtil.hasReadableContent('你好'), isTrue);
      expect(TextUtil.hasReadableContent('第 3 章'), isTrue);
      expect(TextUtil.hasReadableContent('Hello'), isTrue);
      expect(TextUtil.hasReadableContent('１２３'), isTrue);
      expect(TextUtil.hasReadableContent('ひらがな'), isTrue);
      expect(TextUtil.hasReadableContent('한국어'), isTrue);
    });

    test('标点里夹杂一个汉字也算有效', () {
      expect(TextUtil.hasReadableContent('……好……'), isTrue);
    });
  });

  group('TextUtil.filterReadable', () {
    test('保持顺序并剔除无效句', () {
      final List<String> input = <String>[
        '……',
        '第一句有内容。',
        '  ',
        '***',
        '第二句有内容。',
      ];
      expect(
        TextUtil.filterReadable(input),
        <String>['第一句有内容。', '第二句有内容。'],
      );
    });

    test('全部无效时返回空列表', () {
      expect(
        TextUtil.filterReadable(<String>['。', '——', '   ']),
        isEmpty,
      );
    });
  });
}
