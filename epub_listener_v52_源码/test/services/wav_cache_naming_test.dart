import 'package:epub_listener/services/wav_cache_naming.dart';
import 'package:flutter_test/flutter_test.dart';

/// 缓存命名是「写盘」与「统计」两侧的唯一契约。
///
/// 这里的金标准断言故意把字符串格式写死：一旦有人改动格式，已有磁盘缓存
/// 会全部失效（旧文件要等 7 天过期清理），所以必须让测试先红。
void main() {
  group('WavCacheNaming.keyOf 缓存键', () {
    test('格式固定（改动会让已有磁盘缓存全部失效）', () {
      expect(
        WavCacheNaming.keyOf(
          engineType: 'kokoro',
          text: '这是第一句话。',
          speakerId: 3,
          speed: 1.0,
        ),
        'kokoro|这是第一句话。|sid=3|speed=1.0',
      );
    });

    test('引擎 / 音色 / 语速任一变化都必须换 key', () {
      String keyOf({
        String engine = 'kokoro',
        int speaker = 3,
        double speed = 1.0,
      }) =>
          WavCacheNaming.keyOf(
            engineType: engine,
            text: '同一句话。',
            speakerId: speaker,
            speed: speed,
          );

      final String base = keyOf();
      expect(keyOf(engine: 'matcha'), isNot(base));
      expect(keyOf(speaker: 4), isNot(base));
      expect(keyOf(speed: 1.2), isNot(base));
    });

    test('文本变化换 key', () {
      expect(
        WavCacheNaming.keyOf(
          engineType: 'kokoro',
          text: '甲。',
          speakerId: 3,
          speed: 1.0,
        ),
        isNot(
          WavCacheNaming.keyOf(
            engineType: 'kokoro',
            text: '乙。',
            speakerId: 3,
            speed: 1.0,
          ),
        ),
      );
    });
  });

  group('WavCacheNaming.fileNameOf 文件名', () {
    test('形如 <bookId>_<章>_<句>_<hash>.wav', () {
      final String name = WavCacheNaming.fileNameOf(
        bookId: 'b1',
        chapterIndex: 2,
        sentenceIndex: 7,
        engineType: 'kokoro',
        text: '句子。',
        speakerId: 3,
        speed: 1.0,
      );
      expect(name, startsWith('b1_2_7_'));
      expect(name, endsWith('.wav'));
      // 中间是 8 位以内的十六进制 hash
      final String hash = name.substring('b1_2_7_'.length, name.length - 4);
      expect(hash, isNotEmpty);
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(hash), isTrue);
    });

    test('bookId 非法字符被替换为下划线（跨平台文件名安全）', () {
      final String name = WavCacheNaming.fileNameOf(
        bookId: 'a/b:c*d',
        chapterIndex: 0,
        sentenceIndex: 0,
        engineType: 'kokoro',
        text: '句子。',
        speakerId: 3,
        speed: 1.0,
      );
      expect(name, startsWith('a_b_c_d_0_0_'));
      expect(name.contains('/'), isFalse);
      expect(name.contains(':'), isFalse);
    });

    test('同输入稳定，不同章/句互不覆盖', () {
      String nameOf(int chapter, int sentence) => WavCacheNaming.fileNameOf(
            bookId: 'b1',
            chapterIndex: chapter,
            sentenceIndex: sentence,
            engineType: 'kokoro',
            text: '同一句。',
            speakerId: 3,
            speed: 1.0,
          );

      expect(nameOf(1, 1), nameOf(1, 1));
      expect(nameOf(1, 1), isNot(nameOf(1, 2)));
      expect(nameOf(1, 1), isNot(nameOf(2, 1)));
    });
  });
}
