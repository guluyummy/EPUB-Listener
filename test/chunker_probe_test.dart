import 'package:flutter_test/flutter_test.dart';
import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/utils/online_text_chunker.dart';

void main() {
  test('probe chunker completeness', () {
    const String p1 = '第一种情况是句子在开头就被截断，这通常发生在连续朗读多段的时候。第二种情况是句子读到一半突然停止，然后直接跳到下一段去。第三种情况是整段末尾的一两句话完全没有声音，读者会误以为内容跳行了。请仔细分辨这几种情况分别出现了多少次。';
    const String p2 = '他站在山顶上，望着远处翻涌的云海，一句话也说不出来。风吹过衣角，带来松针的清香。过了很久，他才轻声说了一句，我们回去吧。';
    final blocks = [ChapterBlock(sentences: [p1]), ChapterBlock(sentences: [p2])];
    final merged = OnlineTextChunker.mergeBlocks(blocks);
    print('block count=${merged.length}');
    final all = merged.expand((b) => b.sentences).toList();
    for (int i = 0; i < all.length; i++) {
      print('[$i] len=${all[i].runes.length} :: ${all[i]}');
    }
    final joined = all.join();
    final orig = (p1 + p2).replaceAll(RegExp(r'\s'), '');
    final joinedNoSpace = joined.replaceAll(RegExp(r'\s'), '');
    print('orig chars=${orig.runes.length} merged chars=${joinedNoSpace.runes.length}');
    // 检查尾部字符是否保留
    print('orig tail: ${orig.substring(orig.length - 20)}');
    print('merged tail: ${joinedNoSpace.substring(joinedNoSpace.length - 20)}');
  });
}
