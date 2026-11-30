import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/services/epub_service.dart';
import 'package:epub_listener/services/txt_book_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TxtDecoder 编码检测与解码', () {
    test('正确解码无 BOM 的 UTF-8 中文文本并统一换行符', () {
      const String source = '第一章 初入江湖\r\n风吹草动，剑气如霜。\r';
      final Uint8List bytes = Uint8List.fromList(utf8.encode(source));

      expect(
        TxtDecoder.decodeBytes(bytes),
        '第一章 初入江湖\n风吹草动，剑气如霜。\n',
      );
    });

    test('正确解码带 UTF-8 BOM 的文本', () {
      const String source = '序章 启程';
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(source),
      ]);

      expect(TxtDecoder.decodeBytes(bytes), source);
    });

    test('UTF-8 解码失败时自动回退 GBK（中文网文常见编码）', () {
      const String source = '第一章 龙吟虎啸\r\n江湖夜雨十年灯。';
      final Uint8List gbkBytes = Uint8List.fromList(gbk.encode(source));

      expect(
        TxtDecoder.decodeBytes(gbkBytes),
        '第一章 龙吟虎啸\n江湖夜雨十年灯。',
      );
    });

    test('空字节返回空字符串', () {
      expect(TxtDecoder.decodeBytes(Uint8List(0)), '');
    });
  });

  group('TxtChapterSplitter 自动分章', () {
    test('按常见中文章节正则切分并保留前言', () {
      const String content = '''
这是一段简短的序言内容。
第一章 黎明
天亮了，鸟儿开始鸣叫。
第2回：风起
乌云密布，山雨欲来风满楼。
Chapter 3 The End
一切终于尘埃落定。
''';
      final List<TxtChapterSlice> slices =
          TxtChapterSplitter.splitChapters(content);

      expect(slices.length, 4);
      expect(slices[0].title, '序');
      expect(slices[1].title, '第一章 黎明');
      expect(slices[2].title, '第2回：风起');
      expect(slices[3].title, 'Chapter 3 The End');

      expect(
        content.substring(slices[1].startOffset, slices[1].endOffset),
        contains('天亮了'),
      );
    });

    test('超过 50 字符的正文句子不误判为章节标题', () {
      final String longLine = '第一章${'这是一句非常长的正文描述，并不是章节标题' * 3}';
      expect(TxtChapterSplitter.isChapterHeading(longLine), isFalse);
    });

    test('全文无章节标题时按固定字数切分兜底', () {
      final String para = '春风吹拂着大地，万物复苏，生机勃勃。\n';
      final String content = para * 20; // 400 字左右
      final List<TxtChapterSlice> slices = TxtChapterSplitter.splitChapters(
        content,
        fallbackChunkSize: 120,
      );

      expect(slices.length, greaterThan(1));
      expect(slices.first.title, '第 1 部分');
      expect(slices.last.endOffset, content.length);
    });

    test('全文无标题且小于兜底字数时合并为单章', () {
      const String content = '这是一段没有章节标题的短篇故事。';
      final List<TxtChapterSlice> slices =
          TxtChapterSplitter.splitChapters(content);

      expect(slices.length, 1);
      expect(slices.first.title, '第 1 章');
    });
  });

  group('EpubService 统一调度 TXT 解析与分句', () {
    test('支持 GBK 编码 TXT 文件端到端解析并复用分句清洗链路', () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('txt_parser_test_');
      try {
        final File txtFile =
            File('${tempDir.path}${Platform.pathSeparator}江湖录.txt');
        const String raw = '第一章 剑出鞘\r\n少年拔剑出鞘，寒光闪烁。\r\n第二章 风雪夜\r\n大雪纷飞，天地苍茫。';
        await txtFile.writeAsBytes(gbk.encode(raw));

        final EpubService service = EpubService();
        final Book book = await service.parseBook(txtFile.path);

        expect(book.title, '江湖录');
        expect(book.chapters.length, 2);
        expect(book.chapters[0].title, '第一章 剑出鞘');
        expect(book.chapters[1].title, '第二章 风雪夜');

        final List<String> sentences = await service.readChapterSentences(
          filePath: book.filePath,
          chapter: book.chapters[0],
        );
        expect(sentences, isNotEmpty);
        expect(sentences.join(), contains('少年拔剑出鞘'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
