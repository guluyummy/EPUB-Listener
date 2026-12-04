import 'dart:io';

/// 解析结果缓存项
class ParseCacheEntry<T> {
  ParseCacheEntry({
    required this.result,
    required this.fileModified,
    required this.fileSize,
    required this.cachedAt,
  });

  /// 缓存的解析结果
  final T result;

  /// 文件最后修改时间（毫秒时间戳）
  final int fileModified;

  /// 文件大小（字节）
  final int fileSize;

  /// 缓存创建时间
  final DateTime cachedAt;

  /// 检查缓存是否仍然有效
  Future<bool> isValid(String filePath) async {
    final File file = File(filePath);
    if (!await file.exists()) return false;

    final FileStat stat = await file.stat();
    return stat.modified.microsecondsSinceEpoch == fileModified &&
        stat.size == fileSize;
  }
}

/// 解析结果缓存管理器
///
/// 缓存书籍解析结果和文本内容，避免重复读取和解析文件。
class ParseResultCache {
  ParseResultCache._();

  /// 单例实例
  static final ParseResultCache instance = ParseResultCache._();

  /// 书籍元数据缓存（文件路径 -> 解析结果）
  final Map<String, ParseCacheEntry<dynamic>> _bookCache =
      <String, ParseCacheEntry<dynamic>>{};

  /// 完整文本缓存（文件路径 -> 文本内容）
  final Map<String, ParseCacheEntry<String>> _fullTextCache =
      <String, ParseCacheEntry<String>>{};

  /// 最大缓存条目数
  static const int maxCacheSize = 10;
  static const int maxTextBytes = 4 * 1024 * 1024;
  static const int maxTextFileBytes = 2 * 1024 * 1024;
  static const int fullTextBudgetBytes = 12 * 1024 * 1024;

  // Two bytes per UTF-16 code unit is a conservative string payload estimate.
  int get _fullTextBytes => _fullTextCache.values.fold(
        0,
        (int bytes, ParseCacheEntry<String> entry) =>
            bytes + entry.result.length * 2,
      );

  /// 获取缓存的书籍解析结果
  Future<T?> getBook<T>(String filePath) async {
    final ParseCacheEntry<dynamic>? entry = _bookCache[filePath];
    if (entry == null) return null;

    if (!await entry.isValid(filePath)) {
      _bookCache.remove(filePath);
      return null;
    }

    return entry.result as T?;
  }

  /// 缓存书籍解析结果
  Future<void> putBook<T>(String filePath, T book) async {
    final File file = File(filePath);
    if (!await file.exists()) return;

    final FileStat stat = await file.stat();

    _bookCache[filePath] = ParseCacheEntry<T>(
      result: book,
      fileModified: stat.modified.microsecondsSinceEpoch,
      fileSize: stat.size,
      cachedAt: DateTime.now(),
    );

    // 限制缓存大小
    if (_bookCache.length > maxCacheSize) {
      _evictOldest(_bookCache);
    }
  }

  /// 获取缓存的完整文本
  Future<String?> getFullText(String filePath) async {
    final ParseCacheEntry<String>? entry = _fullTextCache[filePath];
    if (entry == null) return null;

    if (!await entry.isValid(filePath)) {
      if (identical(_fullTextCache[filePath], entry)) {
        _fullTextCache.remove(filePath);
      }
      return null;
    }

    if (!identical(_fullTextCache[filePath], entry)) return null;
    _fullTextCache.remove(filePath);
    _fullTextCache[filePath] = entry;
    return entry.result;
  }

  /// 缓存完整文本
  Future<void> putFullText(String filePath, String text,
      {FileStat? sourceStat}) async {
    if (text.length * 2 > maxTextBytes) return;
    final File source = File(filePath);
    if (!await source.exists()) return;
    final FileStat stat = await source.stat();
    if (stat.size > maxTextFileBytes) return;
    if (stat.type != FileSystemEntityType.file ||
        (sourceStat != null &&
            (stat.modified != sourceStat.modified ||
                stat.size != sourceStat.size))) {
      return;
    }
    _fullTextCache.remove(filePath);

    _fullTextCache[filePath] = ParseCacheEntry<String>(
      result: text,
      fileModified: stat.modified.microsecondsSinceEpoch,
      fileSize: stat.size,
      cachedAt: DateTime.now(),
    );

    // 限制缓存大小
    while (_fullTextCache.length > maxCacheSize ||
        _fullTextBytes > fullTextBudgetBytes) {
      _fullTextCache.remove(_fullTextCache.keys.first);
    }
  }

  /// 移除文件的所有缓存
  void invalidate(String filePath) {
    _bookCache.remove(filePath);
    _fullTextCache.remove(filePath);
  }

  /// 清空所有缓存
  void clear() {
    _bookCache.clear();
    _fullTextCache.clear();
  }

  /// 淘汰最旧的缓存条目
  void _evictOldest<T>(Map<String, ParseCacheEntry<T>> cache) {
    if (cache.isEmpty) return;

    String? oldestKey;
    DateTime? oldestTime;

    for (final MapEntry<String, ParseCacheEntry<T>> entry in cache.entries) {
      if (oldestTime == null || entry.value.cachedAt.isBefore(oldestTime)) {
        oldestTime = entry.value.cachedAt;
        oldestKey = entry.key;
      }
    }

    if (oldestKey != null) {
      cache.remove(oldestKey);
    }
  }

  /// 获取缓存统计信息
  Map<String, dynamic> getStats() {
    return <String, dynamic>{
      'bookCacheSize': _bookCache.length,
      'fullTextCacheSize': _fullTextCache.length,
      'fullTextBytes': _fullTextBytes,
      'maxCacheSize': maxCacheSize,
    };
  }
}
