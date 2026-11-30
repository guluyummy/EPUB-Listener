import 'dart:io';
import 'dart:isolate';

import 'package:epubx/epubx.dart';
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../models/chapter_block.dart';
import 'book_parser.dart';
import 'text_processing.dart';

/// EPUB 电子书解析器（后台 Isolate 执行解压、HTML 剥离与分句）。
class EpubBookParser implements BookParser {
  @override
  Future<Book> parseBook(String filePath) async {
    debugPrint('[EPUB] 开始解析: $filePath');
    final Book book = await Isolate.run(() => _parseBookInIsolate(filePath));
    debugPrint('[EPUB] 解析完成: ${book.title}, 章节数=${book.chapters.length}');
    return book;
  }

  @override
  Future<List<ChapterBlock>> readChapterBlocks({
    required String filePath,
    required Chapter chapter,
  }) async {
    debugPrint('[EPUB] 读取章节: ${chapter.index} - ${chapter.title}');
    final List<ChapterBlock> blocks = await Isolate.run(
      () => _readChapterBlocksInIsolate(
        _EpubChapterRequest(
          filePath: filePath,
          chapterIndex: chapter.index,
          contentFileName: chapter.contentFileName,
          anchor: chapter.anchor,
        ),
      ),
    );
    debugPrint(
      '[EPUB] 章节 ${chapter.index} 排版块: ${blocks.length} 块 / '
      '${blocks.fold<int>(0, (int s, ChapterBlock b) => s + b.sentences.length)} 句',
    );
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

  static Future<Book> _parseBookInIsolate(String filePath) async {
    final File file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('EPUB 文件不存在', filePath);
    }

    final EpubBookRef bookRef =
        await EpubReader.openBook(await file.readAsBytes());
    final List<Chapter> chapters = <Chapter>[];

    void flatten(List<EpubChapterRef> refs) {
      for (final EpubChapterRef ref in refs) {
        final String? title = ref.Title;
        chapters.add(
          Chapter(
            index: chapters.length,
            title: title != null && title.trim().isNotEmpty
                ? title.trim()
                : '第 ${chapters.length + 1} 章',
            contentFileName: ref.ContentFileName,
            anchor: ref.Anchor,
          ),
        );
        final List<EpubChapterRef>? sub = ref.SubChapters;
        if (sub != null && sub.isNotEmpty) flatten(sub);
      }
    }

    flatten(await bookRef.getChapters());

    final String? rawTitle = bookRef.Title;
    final String title = rawTitle != null && rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : p.basenameWithoutExtension(filePath);

    return Book(
      id: Book.idFromPath(filePath),
      filePath: filePath,
      title: title,
      author: (bookRef.Author ?? '').trim(),
      chapters: List<Chapter>.unmodifiable(chapters),
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static Future<List<ChapterBlock>> _readChapterBlocksInIsolate(
    _EpubChapterRequest request,
  ) async {
    final File file = File(request.filePath);
    if (!await file.exists()) {
      throw FileSystemException('EPUB 文件不存在', request.filePath);
    }

    final EpubBookRef bookRef =
        await EpubReader.openBook(await file.readAsBytes());
    final List<EpubChapterRef> refs = await bookRef.getChapters();

    EpubChapterRef? target;
    void find(List<EpubChapterRef> list) {
      if (target != null) return;
      for (final EpubChapterRef ref in list) {
        bool matches = true;
        if (request.contentFileName != null &&
            ref.ContentFileName != request.contentFileName) {
          matches = false;
        }
        if (request.anchor != null && ref.Anchor != request.anchor) {
          matches = false;
        }
        if (matches) {
          target = ref;
          return;
        }
        final List<EpubChapterRef>? sub = ref.SubChapters;
        if (sub != null && sub.isNotEmpty) find(sub);
      }
    }

    find(refs);
    if (target == null) {
      throw StateError('未找到章节 index=${request.chapterIndex}');
    }

    final String rawHtml = await target!.readHtmlContent();
    final String plainText = _htmlToText(rawHtml);

    // 按 HTML 块级元素留下的换行切成段落块：渲染层一段一段排版，
    // 朗读层再把每块展开成句子，二者索引天然对齐。
    final List<ChapterBlock> blocks = <ChapterBlock>[];
    for (final String line in plainText.split('\n')) {
      final String cleaned = TextCleaner.clean(line).trim();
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

  static String _htmlToText(String rawHtml) {
    final dom.DocumentFragment document = html_parser.parseFragment(rawHtml);
    for (final dom.Element element in document.querySelectorAll(
      'script, style, head, nav',
    )) {
      element.remove();
    }

    final StringBuffer buffer = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Element) {
        final String tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'math') {
          final String tex = _mathMlToTex(node).trim();
          if (tex.isNotEmpty) {
            final bool isBlock =
                node.attributes['display']?.toLowerCase() == 'block';
            buffer.write(isBlock ? '\n\$\$$tex\$\$\n' : '\$$tex\$');
          }
          return;
        }
        final bool isBlock = _blockTags.contains(tag);
        if (isBlock && buffer.isNotEmpty && !buffer.toString().endsWith('\n')) {
          buffer.writeln();
        }
        for (final dom.Node child in node.nodes) {
          walk(child);
        }
        if (isBlock && buffer.isNotEmpty && !buffer.toString().endsWith('\n')) {
          buffer.writeln();
        }
      } else if (node is dom.Text) {
        buffer.write(node.text);
      }
    }

    for (final dom.Node node in document.nodes) {
      walk(node);
    }
    return buffer.toString();
  }

  static String _mathMlToTex(dom.Element el) {
    final String tag = el.localName?.toLowerCase() ?? '';
    final List<dom.Element> children = el.children;
    switch (tag) {
      case 'mfrac':
        if (children.length >= 2) {
          return '\\frac{${_mathMlToTex(children[0])}}{${_mathMlToTex(children[1])}}';
        }
        return children.map(_mathMlToTex).join();
      case 'msup':
        if (children.length >= 2) {
          return '{${_mathMlToTex(children[0])}}^{${_mathMlToTex(children[1])}}';
        }
        return children.map(_mathMlToTex).join();
      case 'msub':
        if (children.length >= 2) {
          return '{${_mathMlToTex(children[0])}}_{${_mathMlToTex(children[1])}}';
        }
        return children.map(_mathMlToTex).join();
      case 'msqrt':
        return '\\sqrt{${el.nodes.map((dom.Node n) => n is dom.Element ? _mathMlToTex(n) : (n.text ?? '')).join()}}';
      case 'mroot':
        if (children.length >= 2) {
          return '\\sqrt[${_mathMlToTex(children[1])}]{${_mathMlToTex(children[0])}}';
        }
        return children.map(_mathMlToTex).join();
      case 'mi':
      case 'mn':
      case 'mo':
      case 'mtext':
        return el.text.trim();
      default:
        return el.nodes
            .map((dom.Node n) =>
                n is dom.Element ? _mathMlToTex(n) : (n.text ?? ''))
            .join();
    }
  }

  static const Set<String> _blockTags = <String>{
    'p',
    'div',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'li',
    'ul',
    'ol',
    'br',
    'blockquote',
    'section',
    'article',
    'table',
    'tr',
  };
}

class _EpubChapterRequest {
  const _EpubChapterRequest({
    required this.filePath,
    required this.chapterIndex,
    required this.contentFileName,
    required this.anchor,
  });

  final String filePath;
  final int chapterIndex;
  final String? contentFileName;
  final String? anchor;
}
