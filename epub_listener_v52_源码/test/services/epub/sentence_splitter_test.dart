import 'package:epub_listener/services/epub_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SentenceSplitter', () {
    const SentenceSplitter splitter =
        SentenceSplitter(minLength: 30, maxLength: 80);

    test('空文本返回空列表', () {
      expect(splitter.split(''), isEmpty);
      expect(splitter.split('   \n  '), isEmpty);
    });

    test('按中文句末标点切分并保留标点', () {
      final String text = '第一句话很长很长很长很长很长很长很长很长很长很长很长很长。'
          '第二句话很长很长很长很长很长很长很长很长很长很长很长很长！'
          '第三句话很长很长很长很长很长很长很长很长很长很长很长很长？';
      final List<String> sentences = splitter.split(text);
      // 30~80 字区间内相邻短句会被合并，句数不固定，但所有标点与内容必须保留
      expect(sentences, isNotEmpty);
      final String joined = sentences.join('');
      expect(joined, contains('第一句话'));
      expect(joined, contains('第二句话'));
      expect(joined, contains('第三句话'));
      expect(joined, contains('。'));
      expect(joined, contains('！'));
      expect(joined, contains('？'));
      for (final String sentence in sentences) {
        expect(sentence.runes.length, lessThanOrEqualTo(80));
      }
    });

    test('过短句合并到下限长度', () {
      final String text = '你好。世界。今天天气很好。我们出去走走吧。';
      final List<String> sentences = splitter.split(text);
      for (final String sentence in sentences) {
        // 最后一句允许不足下限
        if (sentence != sentences.last) {
          expect(sentence.runes.length, greaterThanOrEqualTo(30));
        }
      }
    });

    test('不切断 emoji（UTF-16 代理对安全）', () {
      final StringBuffer buffer = StringBuffer('表情很多');
      for (int i = 0; i < 30; i++) {
        buffer.write('😀');
      }
      buffer.write('。');
      final List<String> sentences = splitter.split(buffer.toString());
      expect(sentences, isNotEmpty);
      // 每个句子应能重新 runes 化且不含孤立代理
      for (final String sentence in sentences) {
        expect(sentence.runes.length, lessThanOrEqualTo(80));
        expect(sentence, isNot(contains('\u{FFFD}')));
      }
    });

    test('纯标点/符号/空白的碎片不进入朗读列表', () {
      final String text = '……。\n——！\n***？\n　　。\n'
          '这句话有真实内容，必须保留下来。\n'
          '!!!\n'
          '—— …… **** ——';
      final List<String> sentences = splitter.split(text);
      expect(sentences, hasLength(1));
      expect(sentences.single, contains('真实内容'));
    });

    test('超长句按逗号二次切分', () {
      final String clause = '这是一个非常非常非常非常非常非常非常非常长的分句';
      final String text = '$clause，$clause，$clause，$clause。';
      final List<String> sentences = splitter.split(text);
      expect(sentences.length, greaterThan(1));
      for (final String sentence in sentences) {
        expect(sentence.runes.length, lessThanOrEqualTo(80));
      }
    });

    test('无任何标点的超长文本按上限硬切', () {
      final String text = '字' * 250;
      final List<String> sentences = splitter.split(text);
      expect(sentences.length, 4);
      for (final String sentence in sentences.take(3)) {
        expect(sentence.runes.length, 80);
      }
      expect(sentences.join('').length, 250);
    });

    test('英文标点同样生效', () {
      final String text = 'Hello world! How are you? I am fine; thank you.';
      final List<String> sentences = splitter.split(text);
      expect(sentences.join(''), contains('Hello world!'));
    });

    test('默认配置下超过 45 字的长句在最接近中点的软标点处对半切分', () {
      const SentenceSplitter defaultSplitter = SentenceSplitter();
      final String text = '第一部分内容大约有二十五个字左右，'
          '第二部分内容也大约有二十五个字左右，'
          '第三部分收尾一共七十多字。';
      final List<String> sentences = defaultSplitter.split(text);
      expect(sentences.length, greaterThanOrEqualTo(2));
      for (final String s in sentences) {
        expect(s.runes.length, lessThanOrEqualTo(45));
      }
    });

    test('默认配置下无软标点且超过 60 字时按 60 字强制硬切', () {
      const SentenceSplitter defaultSplitter = SentenceSplitter();
      final String text = '字' * 130;
      final List<String> sentences = defaultSplitter.split(text);
      expect(sentences, hasLength(3));
      expect(sentences[0].runes.length, 60);
      expect(sentences[1].runes.length, 60);
      expect(sentences[2].runes.length, 10);
    });

    test('默认配置下超过 45 字的长句支持在破折号处软切分且不拆断双破折号', () {
      const SentenceSplitter defaultSplitter = SentenceSplitter();
      final String text = '这是一段包含破折号的长句子前半部分一共二十五个字左右——'
          '破折号后半部分也大约有二十五个字左右一共五十多字。';
      final List<String> sentences = defaultSplitter.split(text);
      expect(sentences, hasLength(2));
      expect(sentences[0], endsWith('——'));
      expect(sentences[1], isNot(startsWith('—')));
    });

    test('右引号与连续省略号不甩到下一句开头，无标点标题不与正文硬拼', () {
      const SentenceSplitter splitter = SentenceSplitter(
        minLength: 20,
        softSplitLength: 80,
        maxLength: 105,
      );
      final List<String> quoted = splitter.split('“这是为什么？”他问道。');
      expect(quoted.first, startsWith('“'));
      expect(quoted.join(), '“这是为什么？”他问道。');

      final List<String> ellipsis = splitter.split('怎么会这样……真的吗？');
      expect(ellipsis, hasLength(1));
      expect(ellipsis.first, '怎么会这样……真的吗？');

      final List<String> heading = splitter.split('对称性\n由超级专家来评判专家。');
      expect(heading, hasLength(2));
      expect(heading[0], '对称性');
      expect(heading[1], '由超级专家来评判专家。');
    });
  });
}
