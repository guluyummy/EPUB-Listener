import 'package:epub_listener/services/chapter_cache_manager.dart';
import 'package:epub_listener/services/sleep_timer_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SleepTimerController 睡眠定时', () {
    test('播完本章模式可正确设置与取消', () {
      final SleepTimerController controller =
          SleepTimerController(onTimeout: () async {});
      expect(controller.state.isActive, isFalse);

      controller.setAfterChapter();
      expect(controller.state.isActive, isTrue);
      expect(controller.state.afterChapter, isTrue);

      controller.cancel();
      expect(controller.state.isActive, isFalse);
      expect(controller.state.afterChapter, isFalse);

      controller.dispose();
    });

    test('设置分钟数开启倒计时，传 0 关闭', () {
      final SleepTimerController controller =
          SleepTimerController(onTimeout: () async {});

      controller.setMinutes(15);
      expect(controller.state.isActive, isTrue);
      expect(controller.state.remainingSeconds, 15 * 60);

      controller.setMinutes(0);
      expect(controller.state.isActive, isFalse);

      controller.dispose();
    });
  });

  group('ChapterCacheManager 整章后台缓存', () {
    test('逐句缓存完成并保护该章不被清理', () async {
      final ChapterCacheManager manager = ChapterCacheManager();
      final List<int> cachedIndices = <int>[];

      await manager.start(
        bookId: 'book1',
        chapterIndex: 2,
        sentences: const <String>['第一句。', '第二句。', '第三句。'],
        isForegroundBusy: () => false,
        isStillValid: () => true,
        synthesizeSentence: (int i) async => '/tmp/$i.wav',
        onCached: (int i, String _) => cachedIndices.add(i),
      );

      expect(cachedIndices, <int>[0, 1, 2]);
      expect(manager.notifier.value.isComplete, isTrue);
      expect(manager.notifier.value.isCaching, isFalse);
      expect(manager.isChapterProtected('book1', 2), isTrue);

      manager.dispose();
    });

    test('调用 stop 后立即终止剩余后台任务', () async {
      final ChapterCacheManager manager = ChapterCacheManager();
      final List<int> cachedIndices = <int>[];

      await manager.start(
        bookId: 'book1',
        chapterIndex: 0,
        sentences: const <String>['一', '二', '三', '四'],
        isForegroundBusy: () => false,
        isStillValid: () => true,
        synthesizeSentence: (int i) async {
          if (i == 1) manager.stop();
          return '/tmp/$i.wav';
        },
        onCached: (int i, String _) => cachedIndices.add(i),
      );

      expect(cachedIndices, <int>[0]);
      expect(manager.notifier.value.isCaching, isFalse);
      expect(manager.notifier.value.isComplete, isFalse);

      manager.dispose();
    });
  });

  group('ChapterCacheManager 受保护章节集合', () {
    /// 缓存一章（单句，立即完成），返回已登记的 manager。
    Future<ChapterCacheManager> cacheOne(
      ChapterCacheManager manager,
      String bookId,
      int chapterIndex,
    ) async {
      await manager.start(
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentences: const <String>['一句。'],
        isForegroundBusy: () => false,
        isStillValid: () => true,
        synthesizeSentence: (int i) async => '/tmp/$i.wav',
        onCached: (int i, String _) {},
      );
      return manager;
    }

    test('protectedChaptersOf 只返回本书的章节', () async {
      final ChapterCacheManager manager = ChapterCacheManager();
      await cacheOne(manager, 'book_a', 2);
      await cacheOne(manager, 'book_b', 5);

      expect(manager.protectedChaptersOf('book_a'), <int>{2});
      expect(manager.protectedChaptersOf('book_b'), <int>{5});
      expect(manager.protectedChaptersOf('book_c'), isEmpty);

      // 逐章精确判定仍然可用
      expect(manager.isChapterProtected('book_a', 2), isTrue);
      expect(manager.isChapterProtected('book_a', 5), isFalse);

      manager.dispose();
    });

    test('同一章号在不同书之间不会串（bookId 含下划线也安全）', () async {
      final ChapterCacheManager manager = ChapterCacheManager();
      await cacheOne(manager, 'book_1', 3);
      await cacheOne(manager, 'book', 3);

      expect(manager.protectedChaptersOf('book_1'), <int>{3});
      expect(manager.protectedChaptersOf('book'), <int>{3});
      expect(manager.protectedChaptersOf('book_1_3'), isEmpty);

      manager.dispose();
    });

    test('clearProtectedChapters 后不再保护任何章节', () async {
      final ChapterCacheManager manager = ChapterCacheManager();
      await cacheOne(manager, 'book_a', 0);

      manager.clearProtectedChapters();
      expect(manager.protectedChaptersOf('book_a'), isEmpty);

      manager.dispose();
    });
  });
}
