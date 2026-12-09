import 'package:flutter_test/flutter_test.dart';
import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/utils/online_text_chunker.dart';

void main() {
  test('long paragraph > 120 chars must not lose tail', () {
    const String p = '第一章讲述了一个年轻人在山谷中迷路的故事，他沿着溪流一直往上游走，希望能找到出路。溪水清澈见底，偶尔有几条小鱼从石缝中游过。天色渐渐暗了下来，远处的山影变得模糊，他开始有些着急。就在这时，他听见前方传来一阵隐约的钟声，像是从一座古庙里飘出来的。他顺着声音走去，果然在树林深处看见了一座破旧的小庙。庙门半掩着，里面透出微弱的灯光。他推门进去，发现一位老和尚正坐在蒲团上念经。老和尚抬起头，看了他一眼，缓缓说道，你终于来了，我等你很久了。';
    print('原文长度=${p.runes.length}');
    final merged = OnlineTextChunker.mergeBlocks([ChapterBlock(sentences: [p])]);
    final all = merged.expand((b) => b.sentences).toList();
    for (int i = 0; i < all.length; i++) {
      print('[$i] len=${all[i].runes.length} :: ${all[i]}');
    }
    final joined = all.join().replaceAll(RegExp(r'\s'), '');
    final orig = p.replaceAll(RegExp(r'\s'), '');
    print('原文=${orig.runes.length} 合并后=${joined.runes.length} 相差=${orig.runes.length - joined.runes.length}');
    print('原文尾20: ${orig.substring(orig.length - 20)}');
    print('合并尾20: ${joined.substring(joined.length - 20)}');
    expect(joined.runes.length, orig.runes.length, reason: '分块后字符数必须与原文一致');
  });
}
