import 'package:epub_listener/services/epub_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TextCleaner', () {
    test('移除脚注标记但保留正文', () {
      final String result = TextCleaner.clean('这是正文[1]内容[12]。');
      expect(result, '这是正文内容。');
    });

    test('移除单独成行的页码', () {
      final String raw = '第一章内容\n- 12 -\n继续正文\n第 99 页\n结束。';
      final String result = TextCleaner.clean(raw);
      expect(result, contains('第一章内容'));
      expect(result, contains('继续正文'));
      expect(result, contains('结束。'));
      expect(result, isNot(contains('- 12 -')));
      expect(result, isNot(contains('第 99 页')));
    });

    test('解析 HTML 实体', () {
      final String result = TextCleaner.clean('他说&amp;她点头&nbsp;表示&hellip;同意');
      expect(result, '他说&她点头 表示…同意');
    });

    test('解析数字实体并跳过控制字符', () {
      final String result = TextCleaner.clean('A&#160;B&#x2014;C&#0;D');
      expect(result, 'A B—CD');
    });

    test('归一化空白与全角空格', () {
      final String result = TextCleaner.clean('  你好   世界\u{3000}！  ');
      expect(result, '你好 世界 ！');
    });

    test('去除残留 HTML 标签并把 br 转成换行', () {
      final String result = TextCleaner.clean('<p>第一段<br/>第二段</p>');
      expect(result, '第一段\n第二段');
    });

    test('空字符串安全返回', () {
      expect(TextCleaner.clean(''), '');
    });
  });
}
