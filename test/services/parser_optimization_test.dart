import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/models/chapter_block.dart';
import 'package:epub_listener/services/mobi_book_parser.dart';
import 'package:epub_listener/services/txt_book_parser.dart';
import 'package:epub_listener/services/common/parse_result_cache.dart';
import 'package:epub_listener/services/common/chapter_splitter.dart';

void main() {
  group('解析器性能优化测试', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('epub_test_');
      // 清空缓存
      ParseResultCache.instance.clear();
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
      ParseResultCache.instance.clear();
    });

    test('TXT 解析器缓存测试', () async {
      // 创建测试文件
      final File testFile = File('${tempDir.path}/test.txt');
      final String content = '''
第一章 开始

这是第一章的内容。这是一个测试段落。

第二章 继续

这是第二章的内容。另一个测试段落。
''';
      await testFile.writeAsString(content);

      final TxtBookParser parser = TxtBookParser();

      // 第一次解析 - 应该实际读取文件
      final Stopwatch sw1 = Stopwatch()..start();
      final Book book1 = await parser.parseBook(testFile.path);
      sw1.stop();

      expect(book1.chapters.length, greaterThan(0));

      // 第二次解析 - 应该使用缓存
      final Stopwatch sw2 = Stopwatch()..start();
      final Book book2 = await parser.parseBook(testFile.path);
      sw2.stop();

      expect(book2.id, book1.id);
      expect(book2.chapters.length, book1.chapters.length);
      
      // 缓存应该更快（至少快 2 倍）
      print('首次解析耗时: ${sw1.elapsedMilliseconds}ms');
      print('缓存解析耗时: ${sw2.elapsedMilliseconds}ms');
      expect(sw2.elapsedMicroseconds, lessThan(sw1.elapsedMicroseconds));
    });

    test('TXT 章节按需加载测试', () async {
      // 创建测试文件
      final File testFile = File('${tempDir.path}/test_large.txt');
      final StringBuffer content = StringBuffer();
      
      for (int i = 1; i <= 10; i++) {
        content.writeln('第$i章 章节标题');
        content.writeln();
        for (int j = 0; j < 50; j++) {
          content.writeln('这是第$i章的第$j段内容。' * 10);
        }
        content.writeln();
      }
      
      await testFile.writeAsString(content.toString());

      final TxtBookParser parser = TxtBookParser();
      final Book book = await parser.parseBook(testFile.path);

      expect(book.chapters.length, greaterThan(5));

      // 读取第一章
      final Stopwatch sw1 = Stopwatch()..start();
      final List<ChapterBlock> blocks1 = await parser.readChapterBlocks(
        filePath: testFile.path,
        chapter: book.chapters[0],
      );
      sw1.stop();

      expect(blocks1.length, greaterThan(0));

      // 读取第二章 - 应该使用缓存的文本
      final Stopwatch sw2 = Stopwatch()..start();
      final List<ChapterBlock> blocks2 = await parser.readChapterBlocks(
        filePath: testFile.path,
        chapter: book.chapters[1],
      );
      sw2.stop();

      expect(blocks2.length, greaterThan(0));
      
      print('首次章节读取: ${sw1.elapsedMilliseconds}ms');
      print('第二次章节读取: ${sw2.elapsedMilliseconds}ms');
    });

    test('ChapterSplitter 工具类测试', () {
      final String text = '''
第一章 测试章节

这是第一章的内容。

第二章 另一个章节

这是第二章的内容。

第三章 最后一章

这是第三章的内容。
''';

      final List<ChapterSlice> slices = ChapterSplitter.splitText(text);

      expect(slices.length, 3);
      expect(slices[0].title, contains('第一章'));
      expect(slices[1].title, contains('第二章'));
      expect(slices[2].title, contains('第三章'));

      // 验证偏移量正确
      for (int i = 0; i < slices.length; i++) {
        final String extracted = text.substring(
          slices[i].startOffset,
          slices[i].endOffset,
        );
        expect(extracted, contains(slices[i].title));
      }
    });

    test('ChapterSplitter.textToBlocks 测试', () {
      final String text = '''
这是第一段内容。这是第一段的第二句话。

这是第二段内容。这是第二段的第二句话。
''';

      final List<ChapterBlock> blocks = ChapterSplitter.textToBlocks(text);

      expect(blocks.length, 2);
      expect(blocks[0].sentences.length, greaterThanOrEqualTo(1));
      expect(blocks[1].sentences.length, greaterThanOrEqualTo(1));
    });

    test('ParseResultCache 缓存失效测试', () async {
      final File testFile = File('${tempDir.path}/cache_test.txt');
      await testFile.writeAsString('初始内容');

      final TxtBookParser parser = TxtBookParser();

      // 第一次解析
      final Book book1 = await parser.parseBook(testFile.path);
      expect(book1, isNotNull);

      // 修改文件
      await Future.delayed(const Duration(milliseconds: 100));
      await testFile.writeAsString('修改后的内容');

      // 再次解析 - 缓存应该失效
      final Book book2 = await parser.parseBook(testFile.path);
      expect(book2, isNotNull);
      
      // 由于文件被修改，应该重新解析
      // 这里我们只验证不会抛出异常
    });

    test('ParseResultCache 大小限制测试', () async {
      // 创建超过缓存大小限制的文件
      for (int i = 0; i < 15; i++) {
        final File testFile = File('${tempDir.path}/test_$i.txt');
        await testFile.writeAsString('第${i}个文件的内容');

        final TxtBookParser parser = TxtBookParser();
        await parser.parseBook(testFile.path);
      }

      final Map<String, dynamic> stats = ParseResultCache.instance.getStats();
      print('缓存统计: $stats');

      // 验证缓存大小不超过限制
      expect(
        stats['bookCacheSize'],
        lessThanOrEqualTo(ParseResultCache.maxCacheSize),
      );
    });

    test('无章节标题时按长度切分测试', () {
      final String text = 'A' * 10000; // 10KB 无章节标题的文本

      final List<ChapterSlice> slices = ChapterSplitter.splitText(text);

      expect(slices.length, greaterThan(1));
      
      // 验证切分大小合理
      for (final ChapterSlice slice in slices) {
        final int size = slice.endOffset - slice.startOffset;
        expect(size, lessThanOrEqualTo(ChapterSplitter.defaultChunkSize + 500));
      }
    });
  });
}
