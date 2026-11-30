import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/utils/online_text_chunker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OnlineTextChunker', () {
    test('将相邻短句合并为 150-250 字段落且不超过 300 字硬上限', () {
      final List<ChapterBlock> input = List<ChapterBlock>.generate(
        20,
        (int i) => ChapterBlock(
          sentences: <String>[
            '第${i + 1}句测试文本内容，用于验证智能合并分段的连贯性与长度控制。',
          ],
        ),
      );

      final List<ChapterBlock> merged = OnlineTextChunker.mergeBlocks(input);
      expect(merged.length, lessThan(input.length));
      for (int i = 0; i < merged.length; i++) {
        expect(merged[i].sentences.length, 1);
        final int len = merged[i].sentences.first.runes.length;
        expect(len, lessThanOrEqualTo(300));
        if (i < merged.length - 1) {
          expect(len, greaterThanOrEqualTo(150));
        }
      }
    });

    test('超长单句按标点切分且每段不超过 300 字', () {
      final String longSentence = '${'这是一段很长的中文测试句子，包含多个逗号分隔。' * 20}结束。';
      final List<ChapterBlock> merged = OnlineTextChunker.mergeBlocks(
        <ChapterBlock>[
          ChapterBlock(sentences: <String>[longSentence])
        ],
      );

      expect(merged.length, greaterThan(1));
      for (final ChapterBlock block in merged) {
        expect(block.sentences.length, 1);
        expect(block.sentences.first.runes.length, lessThanOrEqualTo(300));
      }
    });
  });
}
