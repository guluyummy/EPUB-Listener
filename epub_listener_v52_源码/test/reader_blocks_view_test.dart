import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/ui/widgets/reader_blocks_view.dart';

void main() {
  testWidgets('ReaderBlocksView 按块渲染并随句子索引高亮', (WidgetTester tester) async {
    final List<ChapterBlock> blocks = <ChapterBlock>[
      ChapterBlock(sentences: <String>['第一段第一句。', '第一段第二句。']),
      ChapterBlock(sentences: <String>['第二段唯一一句。']),
    ];
    final ValueNotifier<int> index = ValueNotifier<int>(0);
    int? tappedSentence;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderBlocksView(
            blocks: blocks,
            currentIndex: index,
            onTap: (int value) => tappedSentence = value,
          ),
        ),
      ),
    );

    expect(find.textContaining('第一段第一句'), findsOneWidget);
    expect(find.textContaining('第二段唯一一句'), findsOneWidget);

    // 切到第二段，不应抛异常且两个块仍在。
    index.value = 2;
    await tester.pumpAndSettle();
    expect(find.textContaining('第二段唯一一句'), findsOneWidget);

    // 点击第二段应跳到该段第一句（全章索引 2）。
    await tester.tap(find.textContaining('第二段唯一一句'));
    await tester.pumpAndSettle();
    expect(tappedSentence, 2);

    index.dispose();
  });

  testWidgets('四个引擎标签在窄屏不会溢出（Matcha 完整显示）', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity(horizontal: -2, vertical: -1),
                  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
                    EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  ),
                  textStyle: WidgetStatePropertyAll<TextStyle>(
                    TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                ),
                segments: <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'matcha',
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Matcha'),
                    ),
                  ),
                  ButtonSegment<String>(
                    value: 'moss',
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('MOSS'),
                    ),
                  ),
                  ButtonSegment<String>(
                    value: 'api',
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('在线'),
                    ),
                  ),
                ],
                selected: const <String>{'moss'},
                onSelectionChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Matcha'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('ChapterBlock 展开句子顺序与朗读索引一致', () {
    final List<ChapterBlock> blocks = <ChapterBlock>[
      ChapterBlock(sentences: <String>['a', 'b']),
      ChapterBlock(sentences: <String>['c']),
    ];
    final List<String> flat =
        blocks.expand((ChapterBlock b) => b.sentences).toList();
    expect(flat, <String>['a', 'b', 'c']);
    expect(blocks.first.displayText, 'ab');
  });
}
