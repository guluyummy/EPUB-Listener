import 'dart:io';

import 'package:epub_listener/services/common/parse_result_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ParseResultCache cache = ParseResultCache.instance;

  setUp(cache.clear);
  tearDown(cache.clear);

  test('full text cache shares text across reads and enforces byte budget',
      () async {
    final Directory dir = await Directory.systemTemp.createTemp('parse-cache-');
    addTearDown(() => dir.delete(recursive: true));
    final File source = File('${dir.path}/book.txt');
    await source.writeAsString('source');

    await cache.putFullText(source.path, 'shared text');
    expect(await cache.getFullText(source.path), 'shared text');

    await cache.putFullText(
      source.path,
      'x' * (ParseResultCache.maxTextBytes ~/ 2 + 1),
    );
    expect(cache.getStats()['fullTextCacheSize'], 1);
    expect(await cache.getFullText(source.path), 'shared text');
    expect(
      cache.getStats()['fullTextBytes'],
      lessThanOrEqualTo(ParseResultCache.fullTextBudgetBytes),
    );
  });

  test('file modification within one second invalidates cached text', () async {
    final Directory dir = await Directory.systemTemp.createTemp('parse-cache-');
    addTearDown(() => dir.delete(recursive: true));
    final File source = File('${dir.path}/book.txt');
    await source.writeAsString('first');
    await cache.putFullText(source.path, 'old decoded text');

    final DateTime modified = (await source.stat()).modified;
    await source.writeAsString('other');
    await source.setLastModified(modified.add(const Duration(milliseconds: 1)));

    expect(await cache.getFullText(source.path), isNull);
  });
}
