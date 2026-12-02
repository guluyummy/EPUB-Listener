import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as html_dom;
import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'text_processing.dart';

/// HTML 文档元数据
class _HtmlMetadata {
  const _HtmlMetadata({
    required this.title,
    required this.author,
    required this.fullText,
  });

  final String title;
  final String author;
  final String fullText;
}

/// HTML/MHTML 文档解析器。
///
/// 实现说明：
/// - 解析 HTML 文档结构
/// - 提取 <title> 和 <meta> 标签中的元数据
/// - 移除脚本、样式等非内容元素
/// - 提取纯文本内容并自动分章
/// - 支持单文件 HTML 和 MHTML (MIME HTML)
class HtmlBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    debugPrint('[HTML] 开始解析: $filePath');
    final Book book = await Isolate.run(() => _parseInIsolate(filePath));
    debugPrint('[HTML] 解析完成: ${book.title}, 章节数=${book.chapters.length}');
    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[HTML] 读取章节: ${chapter.index} - ${chapter.title}');
    final List<ChapterBlock> blocks = await Isolate.run(
      () => _readChapterBlocksInIsolate(
        filePath: filePath,
        chapter: chapter,
      ),
    );
    debugPrint('[HTML] 章节读取完成: ${blocks.length} 块');
    return blocks;
  }

  @override
  Future<List<String>> readChapterSentences({
    required String filePath,
    required Chapter chapter,
  }) async {
    final List<ChapterBlock> blocks = await readChapterBlocks(
      filePath: filePath,
      chapter: chapter,
    );
    return blocks
        .expand((ChapterBlock b) => b.sentences)
        .toList(growable: false);
  }

  static Future<Book> _parseInIsolate(String filePath) async {
    final _HtmlMetadata metadata = await _extractMetadata(filePath);
    final List<Chapter> chapters = _splitIntoChapters(
      fullText: metadata.fullText,
      title: metadata.title,
    );

    return Book(
      id: p.basenameWithoutExtension(filePath),
      filePath: filePath,
      title: metadata.title,
      author: metadata.author,
      chapters: chapters,
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 从 HTML 文件中提取元数据和文本内容
  static Future<_HtmlMetadata> _extractMetadata(String filePath) async {
    final File file = File(filePath);
    String htmlContent = await file.readAsString();

    // 如果是 MHTML 文件，提取 HTML 部分
    if (filePath.toLowerCase().endsWith('.mhtml') || filePath.toLowerCase().endsWith('.mht')) {
      htmlContent = _extractHtmlFromMhtml(htmlContent);
    }

    // 解析 HTML
    final html_dom.Document document = html_parser.parse(htmlContent);

    // 提取标题
    String title = p.basenameWithoutExtension(filePath);
    final html_dom.Element? titleElement = document.querySelector('title');
    if (titleElement != null && titleElement.text.trim().isNotEmpty) {
      title = titleElement.text.trim();
    }

    // 提取作者（从 meta 标签）
    String author = '未知作者';
    final html_dom.Element? authorMeta = document.querySelector('meta[name="author"]');
    if (authorMeta != null) {
      final String? content = authorMeta.attributes['content'];
      if (content != null && content.trim().isNotEmpty) {
        author = content.trim();
      }
    }

    // 移除不需要的元素
    _removeUnwantedElements(document);

    // 提取纯文本内容
    final String fullText = _extractTextFromElement(document.body);

    if (fullText.isEmpty) {
      throw Exception('HTML 文档为空或无法提取文本内容');
    }

    return _HtmlMetadata(
      title: title,
      author: author,
      fullText: fullText,
    );
  }

  /// 从 MHTML 内容中提取 HTML 部分
  static String _extractHtmlFromMhtml(String mhtmlContent) {
    // MHTML 是 MIME multipart 格式，查找 text/html 部分
    final RegExp htmlBoundary = RegExp(
      r'Content-Type:\s*text/html[^\r\n]*\r?\n(?:\r?\n)?([\s\S]*?)(?=\r?\n--)',
      multiLine: true,
    );

    final RegExpMatch? match = htmlBoundary.firstMatch(mhtmlContent);
    if (match != null && match.groupCount >= 1) {
      return match.group(1) ?? mhtmlContent;
    }

    // 如果没有找到 MIME 边界，尝试直接查找 HTML 标签
    final int htmlStart = mhtmlContent.indexOf('<html');
    final int htmlEnd = mhtmlContent.lastIndexOf('</html>');
    if (htmlStart >= 0 && htmlEnd > htmlStart) {
      return mhtmlContent.substring(htmlStart, htmlEnd + 7);
    }

    // 如果都失败，返回原内容
    return mhtmlContent;
  }

  /// 移除不需要的元素（脚本、样式、导航等）
  static void _removeUnwantedElements(html_dom.Document document) {
    // 移除脚本
    document.querySelectorAll('script').forEach((html_dom.Element element) {
      element.remove();
    });

    // 移除样式
    document.querySelectorAll('style').forEach((html_dom.Element element) {
      element.remove();
    });

    // 移除导航和侧边栏
    document.querySelectorAll('nav, aside, header, footer').forEach((html_dom.Element element) {
      element.remove();
    });

    // 移除常见的非内容类名
    final List<String> removeClasses = <String>[
      'navigation',
      'nav',
      'sidebar',
      'menu',
      'ad',
      'advertisement',
      'comments',
      'footer',
      'header',
    ];

    for (final String className in removeClasses) {
      document.querySelectorAll('.$className').forEach((html_dom.Element element) {
        element.remove();
      });
    }
  }

  /// 递归提取元素中的文本内容
  static String _extractTextFromElement(html_dom.Element? element) {
    if (element == null) return '';

    final StringBuffer buffer = StringBuffer();

    void traverse(html_dom.Node node) {
      if (node is html_dom.Text) {
        final String text = node.text.trim();
        if (text.isNotEmpty) {
          buffer.write(text);
          buffer.write(' ');
        }
      } else if (node is html_dom.Element) {
        // 块级元素前后添加换行
        final List<String> blockElements = <String>[
          'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
          'li', 'tr', 'br', 'hr', 'article', 'section',
        ];

        final bool isBlock = blockElements.contains(node.localName?.toLowerCase());
        if (isBlock && buffer.isNotEmpty) {
          buffer.write('\n');
        }

        for (final html_dom.Node child in node.nodes) {
          traverse(child);
        }

        if (isBlock) {
          buffer.write('\n');
        }
      }
    }

    traverse(element);

    // 清理多余空白
    String text = buffer.toString();
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    text = text.replaceAll(RegExp(r' {2,}'), ' ');
    return text.trim();
  }

  /// 将全文本切分成章节（使用智能章节识别）
  static List<Chapter> _splitIntoChapters({
    required String fullText,
    required String title,
  }) {
    final List<String> lines = fullText.split('\n');
    final List<_ChapterSlice> slices = <_ChapterSlice>[];

    // 章节标题正则（支持中英文）
    final RegExp chapterPattern = RegExp(
      r'^(?:'
      r'第[0-9一二三四五六七八九十百零〇]+[章节回卷部篇集]|'
      r'[0-9一二三四五六七八九十百零〇]+[\s、\.]*[章节回卷部篇集]|'
      r'Chapter\s+[0-9]+|'
      r'CHAPTER\s+[0-9]+|'
      r'[0-9]+[\s\.、]*.*'
      r')[：:\s]*.{0,30}',
      caseSensitive: false,
    );

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();
      if (line.isEmpty) continue;

      if (chapterPattern.hasMatch(line) && line.length < 50) {
        if (slices.isNotEmpty) {
          slices.last.endLine = i - 1;
        }
        slices.add(_ChapterSlice(
          title: line,
          startLine: i,
          endLine: lines.length - 1,
        ));
      }
    }

    // 如果没有识别到章节，创建默认章节
    if (slices.isEmpty || (slices.isNotEmpty && slices.first.startLine > 10)) {
      slices.insert(
        0,
        _ChapterSlice(
          title: '开始',
          startLine: 0,
          endLine: slices.isNotEmpty ? slices.first.startLine - 1 : lines.length - 1,
        ),
      );
    }

    if (slices.isEmpty) {
      slices.add(_ChapterSlice(
        title: title,
        startLine: 0,
        endLine: lines.length - 1,
      ));
    }

    return slices.asMap().entries.map((MapEntry<int, _ChapterSlice> entry) {
      final int index = entry.key;
      final _ChapterSlice slice = entry.value;
      return Chapter(
        index: index,
        title: slice.title,
        startOffset: slice.startLine,
        endOffset: slice.endLine,
      );
    }).toList();
  }

  static Future<List<ChapterBlock>> _readChapterBlocksInIsolate({
    required String filePath,
    required Chapter chapter,
  }) async {
    final _HtmlMetadata metadata = await _extractMetadata(filePath);
    final List<String> lines = metadata.fullText.split('\n');

    final int startLine = chapter.startOffset ?? 0;
    final int endLine = (chapter.endOffset ?? lines.length - 1).clamp(0, lines.length - 1);
    final String chapterText = lines
        .sublist(startLine, endLine + 1)
        .join('\n')
        .trim();

    if (chapterText.isEmpty) {
      return <ChapterBlock>[];
    }

    // 使用空行作为段落边界分段
    final List<ChapterBlock> blocks = <ChapterBlock>[];
    for (final String paragraph in chapterText.split(RegExp(r'\n\s*\n'))) {
      final String cleaned = TextCleaner.clean(paragraph).trim();
      if (cleaned.isEmpty) continue;
      final List<String> sentences = const SentenceSplitter(
        minLength: 20,
        softSplitLength: 80,
        maxLength: 105,
      ).split(cleaned);
      if (sentences.isEmpty) continue;
      blocks.add(ChapterBlock(sentences: sentences));
    }

    return blocks;
  }
}

/// 章节切片（内部使用）
class _ChapterSlice {
  _ChapterSlice({
    required this.title,
    required this.startLine,
    required this.endLine,
  });

  final String title;
  final int startLine;
  int endLine;
}
