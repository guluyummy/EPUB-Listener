import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'epub_book_parser.dart';
import 'txt_book_parser.dart';

export 'text_processing.dart';

/// 书籍解析统一服务：按扩展名分发给 [EpubBookParser] 或 [TxtBookParser]。
class EpubService implements BookParser {
  EpubService({
    BookParser? epubParser,
    BookParser? txtParser,
  })  : _epubParser = epubParser ?? EpubBookParser(),
        _txtParser = txtParser ?? TxtBookParser();

  final BookParser _epubParser;
  final BookParser _txtParser;

  BookParser _parserFor(String filePath) {
    final String ext = p.extension(filePath).toLowerCase();
    if (ext == '.txt') return _txtParser;
    return _epubParser;
  }

  @override
  Future<Book> parseBook(String filePath) =>
      _parserFor(filePath).parseBook(filePath);

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) =>
      _parserFor(filePath).readChapterBlocks(
        filePath: filePath,
        chapter: chapter,
      );

  @override
  Future<List<String>> readChapterSentences({
    required String filePath,
    required Chapter chapter,
  }) =>
      _parserFor(filePath).readChapterSentences(
        filePath: filePath,
        chapter: chapter,
      );
}
