import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/utils/online_text_chunker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rechunkForOnline preserves natural paragraph boundaries 1:1', () {
    const String p1 =
        '我们全球化贸易和制造业、引入机器人和人工智能系统的速度，远远快于我们设计社会安全网、贸易激增保护器和教育提升选项速度——这些本应让被卷入这场转型的人拥有时间、空间和工具去兴旺。';
    const String p2 = '决策通常有清晰的后果，而且很可能在负责人离任之前就为人所知。';
    const String p3 =
        '结果的责任高度分散，结果可能要在选举举行、决定作出多年——甚至几十年——之后才变得清晰。';

    final List<ChapterBlock> input = <ChapterBlock>[
      ChapterBlock(sentences: const <String>[p1]),
      ChapterBlock(sentences: const <String>[p2]),
      ChapterBlock(sentences: const <String>[p3]),
    ];

    final List<ChapterBlock> output = OnlineTextChunker.rechunkForOnline(input);

    // 页面段落数与每段展示文本必须与原书自然段 100% 一致。
    expect(output.length, input.length);
    expect(output[0].displayText, p1);
    expect(output[1].displayText, p2);
    expect(output[2].displayText, p3);

    // 首段内部被拆成短片，首片足够短以实现 2x 更快首句出声。
    expect(output[0].sentences.length, greaterThanOrEqualTo(2));
    expect(
      output[0].sentences.first.runes.length,
      lessThanOrEqualTo(OnlineTextChunker.onlineFirstChunkMaxChars + 14),
    );
    for (final String chunk in output[0].sentences) {
      expect(
        chunk.runes.length,
        lessThanOrEqualTo(OnlineTextChunker.onlineHardMaxChars + 10),
      );
    }
  });

  test('rechunkForOnline never splits inside LaTeX formulas', () {
    const String formula = r'$$\sum_{i=1}^{n} (x_i - \bar{x})^2 = \sigma^2 n$$';
    const String para = '在统计学中，样本方差满足如下恒等式：$formula，这是方差分解的基础结论之一，我们将在下一节展开证明。';
    final List<ChapterBlock> out = OnlineTextChunker.rechunkForOnline(
      <ChapterBlock>[
        ChapterBlock(sentences: const <String>[para]),
      ],
    );

    expect(out.length, 1);
    expect(out.first.displayText, para);
    expect(
      out.first.sentences.any((String s) => s.contains(formula)),
      isTrue,
      reason: '公式必须完整保留在同一朗读分片内，不得拦腰切开',
    );
  });
}
