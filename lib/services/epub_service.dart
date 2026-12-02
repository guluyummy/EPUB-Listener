import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'epub_book_parser.dart';
import 'txt_book_parser.dart';
import 'mobi_book_parser.dart';
// import 'pdf_book_parser.dart'; // PDF支持暂时移除，待解决依赖问题

export 'text_processing.dart';

/// 书籍解析统一服务：按扩展名分发给不同格式解析器。
///
/// 支持格式：
/// - EPUB (.epub) - 完整支持章节、格式、公式
/// - TXT (.txt) - 纯文本，自动分章
/// - MOBI/AZW (.mobi, .azw, .azw3) - 提取纯文本并自动分章
class EpubService implements BookParser {
  EpubService({
    BookParser? epubParser,
    BookParser? txtParser,
    BookParser? mobiParser,
  })  : _epubParser = epubParser ?? EpubBookParser(),
        _txtParser = txtParser ?? TxtBookParser(),
        _mobiParser = mobiParser ?? MobiBookParser();

  final BookParser _epubParser;
  final BookParser _txtParser;
  final BookParser _mobiParser;

  BookParser _parserFor(String filePath) {
    final String ext = p.extension(filePath).toLowerCase();
    switch (ext) {
      case '.txt':
        return _txtParser;
      case '.mobi':
      case '.azw':
      case '.azw3':
        return _mobiParser;
      case '.epub':
      default:
        return _epubParser;
    }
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
