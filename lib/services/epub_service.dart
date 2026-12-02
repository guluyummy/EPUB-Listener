import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'epub_book_parser.dart';
import 'txt_book_parser.dart';
import 'mobi_book_parser.dart';
import 'docx_book_parser.dart';
import 'rtf_book_parser.dart';
import 'html_book_parser.dart';
// import 'pdf_book_parser.dart'; // PDF支持暂时移除，待解决依赖问题

export 'text_processing.dart';

/// 书籍解析统一服务：按扩展名分发给不同格式解析器。
///
/// 支持格式：
/// - EPUB (.epub) - 完整支持章节、格式、公式
/// - TXT (.txt) - 纯文本，自动分章
/// - MOBI/AZW (.mobi, .azw, .azw3) - 提取纯文本并自动分章
/// - DOCX (.docx) - Microsoft Word 文档，提取纯文本并自动分章
/// - RTF (.rtf) - 富文本格式，提取纯文本并自动分章
/// - HTML/MHTML (.html, .htm, .mhtml, .mht) - 网页格式，提取纯文本并自动分章
class EpubService implements BookParser {
  EpubService({
    BookParser? epubParser,
    BookParser? txtParser,
    BookParser? mobiParser,
    BookParser? docxParser,
    BookParser? rtfParser,
    BookParser? htmlParser,
  })  : _epubParser = epubParser ?? EpubBookParser(),
        _txtParser = txtParser ?? TxtBookParser(),
        _mobiParser = mobiParser ?? MobiBookParser(),
        _docxParser = docxParser ?? DocxBookParser(),
        _rtfParser = rtfParser ?? RtfBookParser(),
        _htmlParser = htmlParser ?? HtmlBookParser();

  final BookParser _epubParser;
  final BookParser _txtParser;
  final BookParser _mobiParser;
  final BookParser _docxParser;
  final BookParser _rtfParser;
  final BookParser _htmlParser;

  BookParser _parserFor(String filePath) {
    final String ext = p.extension(filePath).toLowerCase();
    switch (ext) {
      case '.txt':
        return _txtParser;
      case '.mobi':
      case '.azw':
      case '.azw3':
        return _mobiParser;
      case '.docx':
        return _docxParser;
      case '.rtf':
        return _rtfParser;
      case '.html':
      case '.htm':
      case '.mhtml':
      case '.mht':
        return _htmlParser;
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
