import '../models/book.dart';
import '../models/chapter_block.dart';

/// 书籍解析统一接口：屏蔽 EPUB / TXT 等格式差异，输出统一的 [Book] 与句子列表。
abstract interface class BookParser {
  /// 解析书籍元数据与章节目录（应在后台 Isolate 执行）。
  Future<Book> parseBook(String filePath);

  /// 读取指定章节并切分为排版块（段落 / 标题 / 独立公式块）。
  ///
  /// 渲染层消费 [ChapterBlock.displayText]，朗读层消费展开后的
  /// [ChapterBlock.sentences]，两者索引严格对齐。
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  });

  /// 读取指定章节并切分为可朗读句子列表（应在后台 Isolate 执行）。
  Future<List<String>> readChapterSentences({
    required String filePath,
    required Chapter chapter,
  });
}
