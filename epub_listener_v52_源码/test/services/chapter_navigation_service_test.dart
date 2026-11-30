import 'dart:async';
import 'dart:io';

import 'package:epub_listener/models/book.dart';
import 'package:epub_listener/services/chapter_navigation_service.dart';
import 'package:epub_listener/services/tts_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final Book book = Book(
    id: 'test',
    filePath: '',
    title: '测试',
    author: '',
    chapters:
        List<Chapter>.generate(4, (int i) => Chapter(index: i, title: '$i')),
  );
  const ChapterNavigationService navigation = ChapterNavigationService(
    retryDelay: Duration.zero,
  );

  test('只跳过成功读取的空章节', () async {
    final List<int> visited = <int>[];
    final LoadedChapter? result = await navigation.loadNext(
      book: book,
      afterChapter: 0,
      isStillValid: () => true,
      loader: (_, int i) async {
        visited.add(i);
        return i == 1 ? <String>[] : <String>['正文'];
      },
    );
    expect(visited, <int>[1, 2]);
    expect(result?.index, 2);
    expect(result?.sentences, <String>['正文']);
  });

  test('临时读取失败重试一次', () async {
    int attempts = 0;
    final LoadedChapter? result = await navigation.loadNext(
      book: book,
      afterChapter: 0,
      isStillValid: () => true,
      loader: (_, __) async {
        if (++attempts == 1) throw const FileSystemException('暂时不可读');
        return <String>['正文'];
      },
    );
    expect(attempts, 2);
    expect(result?.index, 1);
  });

  test('读取失败耗尽后抛出章节异常，不推进到后续章', () async {
    final List<int> visited = <int>[];
    await expectLater(
        navigation.loadNext(
          book: book,
          afterChapter: 0,
          isStillValid: () => true,
          loader: (_, int i) async {
            visited.add(i);
            throw const FileSystemException('不可读');
          },
        ),
        throwsA(isA<ChapterLoadException>().having(
          (ChapterLoadException e) => e.chapterIndex,
          'chapterIndex',
          1,
        )));
    expect(visited, <int>[1, 1]);
  });

  test('格式错误直接上报', () async {
    int attempts = 0;
    await expectLater(
        navigation.loadNext(
          book: book,
          afterChapter: 0,
          isStillValid: () => true,
          loader: (_, __) async {
            attempts++;
            throw const FormatException('正文损坏');
          },
        ),
        throwsA(isA<ChapterLoadException>()));
    expect(attempts, 1);
  });

  test('加载完成时已切书则取消，停止后续章节请求', () async {
    bool valid = true;
    final Completer<List<String>> pending = Completer<List<String>>();
    final Future<LoadedChapter?> result = navigation.loadNext(
      book: book,
      afterChapter: 0,
      isStillValid: () => valid,
      loader: (_, __) => pending.future,
    );
    final Future<void> expectation =
        expectLater(result, throwsA(isA<TtsCancelledException>()));
    valid = false;
    pending.complete(<String>[]);
    await expectation;
  });

  test('全部空章返回书末', () async {
    expect(
        await navigation.loadNext(
          book: book,
          afterChapter: 0,
          isStillValid: () => true,
          loader: (_, __) async => <String>[],
        ),
        isNull);
  });
}
