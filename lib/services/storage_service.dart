import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../models/playback_progress.dart';
import '../models/tts_api_config.dart';
import '../utils/path_util.dart';
import 'common/file_format_validator.dart';
import 'tts_isolate_service.dart';

/// 本地持久化服务：书架、模型路径、断点进度。
///
/// 个人自用数据量小，采用 shared_preferences + JSON，保持轻量，
/// 避免引入 sqflite 样板代码（符合最小依赖与轻量状态管理要求）。
class StorageService {
  StorageService._();

  static final StorageService instance = StorageService._();

  static const String _keyBooks = 'books_json';
  static const String _keyModelDir = 'kokoro_model_dir';
  static const String _keyProgressPrefix = 'progress_';
  static const String _keyThemeColorIndex = 'theme_color_index';
  static const String _keyNumThreads = 'tts_num_threads';
  static const String _keyFontSize = 'reader_font_size';
  static const String _keyTtsApiConfig = 'tts_api_config';

  SharedPreferences? _prefs;

  Future<SharedPreferences> get _store async {
    final SharedPreferences? cached = _prefs;
    if (cached != null) return cached;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    return prefs;
  }

  // ---------- 书架 ----------

  Future<List<Book>> loadBooks() async {
    final SharedPreferences prefs = await _store;
    final String raw = prefs.getString(_keyBooks) ?? '[]';
    try {
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      final List<Book> books = decoded
          .map((dynamic e) => Book.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      debugPrint('[Storage] 书架加载: ${books.length} 本');
      return books;
    } catch (e) {
      debugPrint('[Storage] 书架解析失败，返回空: $e');
      return const <Book>[];
    }
  }

  Future<void> saveBooks(List<Book> books) async {
    final SharedPreferences prefs = await _store;
    final String raw = jsonEncode(
      books.map((Book b) => b.toJson()).toList(growable: false),
    );
    await prefs.setString(_keyBooks, raw);
    debugPrint('[Storage] 书架保存: ${books.length} 本');
  }

  Future<void> addBook(Book book) async {
    final List<Book> books = await loadBooks();
    if (books.any((Book b) => b.id == book.id)) return;
    await saveBooks(<Book>[...books, book]);
  }

  Future<void> removeBook(String bookId) async {
    final List<Book> books = await loadBooks();
    Book? target;
    for (final Book b in books) {
      if (b.id == bookId) {
        target = b;
        break;
      }
    }
    await saveBooks(books.where((Book b) => b.id != bookId).toList());
    final SharedPreferences prefs = await _store;
    await prefs.remove('$_keyProgressPrefix$bookId');

    // 安全清理沙盒内书籍副本与对应 WAV 缓存目录
    if (target != null && target.filePath.isNotEmpty) {
      try {
        final Directory docDir = await PathUtil.appDocumentsDir();
        final String docPath = p.normalize(docDir.path);
        final String filePath = p.normalize(target.filePath);
        if (p.isWithin(docPath, filePath)) {
          final File bookFile = File(filePath);
          if (await bookFile.exists()) {
            await bookFile.delete();
          }
        }
      } catch (e) {
        debugPrint('[Storage] 清理沙盒书籍文件失败（忽略）: $e');
      }
    }
    try {
      await TtsIsolateService.cleanupBefore(
        bookId: bookId,
        chapterIndex: 0x7fffffff,
        beforeIndex: 0,
      );
    } catch (e) {
      debugPrint('[Storage] 清理书籍 WAV 缓存失败（忽略）: $e');
    }
    debugPrint('[Storage] 已删除书籍及沙盒缓存: $bookId');
  }

  // ---------- 模型配置 ----------

  Future<String?> getModelDir() async {
    final SharedPreferences prefs = await _store;
    return prefs.getString(_keyModelDir);
  }

  Future<void> setModelDir(String path) async {
    final SharedPreferences prefs = await _store;
    await prefs.setString(_keyModelDir, path);
    debugPrint('[Storage] 模型目录已保存: $path');
  }

  Future<int> getThemeColorIndex() async {
    final SharedPreferences prefs = await _store;
    return prefs.getInt(_keyThemeColorIndex) ?? 0;
  }

  Future<void> setThemeColorIndex(int index) async {
    final SharedPreferences prefs = await _store;
    await prefs.setInt(_keyThemeColorIndex, index);
  }

  Future<int> getNumThreads() async {
    final SharedPreferences prefs = await _store;
    return (prefs.getInt(_keyNumThreads) ?? 4).clamp(2, 8);
  }

  Future<void> setNumThreads(int threads) async {
    final SharedPreferences prefs = await _store;
    await prefs.setInt(_keyNumThreads, threads.clamp(2, 8));
  }

  Future<int> getDenoiseLevelIndex() async {
    final SharedPreferences prefs = await _store;
    return (prefs.getInt('denoise_level') ?? 1).clamp(0, 2);
  }

  Future<void> setDenoiseLevelIndex(int index) async {
    final SharedPreferences prefs = await _store;
    await prefs.setInt('denoise_level', index.clamp(0, 2));
  }

  Future<bool> getShowPerfOverlay() async {
    final SharedPreferences prefs = await _store;
    return prefs.getBool('show_perf_overlay') ?? false;
  }

  Future<void> setShowPerfOverlay(bool value) async {
    final SharedPreferences prefs = await _store;
    await prefs.setBool('show_perf_overlay', value);
  }

  Future<bool> getReaderMode() async {
    final SharedPreferences prefs = await _store;
    return prefs.getBool('reader_mode') ?? true;
  }

  Future<void> setReaderMode(bool value) async {
    final SharedPreferences prefs = await _store;
    await prefs.setBool('reader_mode', value);
  }

  Future<double> getFontSize() async {
    final SharedPreferences prefs = await _store;
    return (prefs.getDouble(_keyFontSize) ?? 17.0).clamp(14.0, 26.0);
  }

  Future<void> setFontSize(double size) async {
    final SharedPreferences prefs = await _store;
    await prefs.setDouble(_keyFontSize, size.clamp(14.0, 26.0));
  }

  Future<TtsApiConfig> getTtsApiConfig() async {
    final SharedPreferences prefs = await _store;
    final String? raw = prefs.getString(_keyTtsApiConfig);
    if (raw == null || raw.isEmpty) return const TtsApiConfig();
    try {
      return TtsApiConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('[Storage] 在线 TTS 配置解析失败: $e');
      return const TtsApiConfig();
    }
  }

  Future<void> setTtsApiConfig(TtsApiConfig config) async {
    final SharedPreferences prefs = await _store;
    await prefs.setString(_keyTtsApiConfig, jsonEncode(config.toJson()));
  }

  // ---------- 断点进度 ----------

  Future<PlaybackProgress?> getProgress(String bookId) async {
    final SharedPreferences prefs = await _store;
    final String? raw = prefs.getString('$_keyProgressPrefix$bookId');
    if (raw == null) return null;
    try {
      return PlaybackProgress.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (e) {
      debugPrint('[Storage] 进度解析失败: $e');
      return null;
    }
  }

  Future<void> saveProgress(PlaybackProgress progress) async {
    final SharedPreferences prefs = await _store;
    final PlaybackProgress stamped = progress.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await prefs.setString(
      '$_keyProgressPrefix${progress.bookId}',
      jsonEncode(stamped.toJson()),
    );
  }

  // ---------- 文件导入（iOS 沙盒 / Android content:// 适配） ----------

  /// 把外部选中的电子书拷贝到 App 私有文档目录，返回新路径。
  ///
  /// iOS 重启后外部临时 URI 权限会失效，必须落地到私有目录。
  Future<Book> importEpub(String sourcePath) async {
    FileFormatValidator.rejectUnsupportedBookName(sourcePath);
    final File source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException('源文件不存在', sourcePath);
    }

    final String id = Book.idFromPath(sourcePath);
    final String ext = _normalizedBookExt(sourcePath);
    final String destPath = await _destPath(id, ext);
    await source.copy(destPath);
    debugPrint('[Storage] 书籍已导入私有目录: $destPath');

    return Book(
      id: id,
      filePath: destPath,
      title: p.basenameWithoutExtension(sourcePath),
      author: '',
      chapters: const <Chapter>[],
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 无本地路径场景的兜底导入：按字节流写入私有目录。
  ///
  /// Android 文件选择器可能只给 `content://` URI（`PlatformFile.path == null`），
  /// 或给出的缓存路径不可读，此时无法 `File.copy`。改为流式落盘：
  /// 既解决权限/URI 问题，也避免把整本电子书一次性读进内存。
  Future<Book> importEpubStream({
    required String fileName,
    required Stream<List<int>> byteStream,
  }) async {
    final String rawName = p.basename(fileName).trim();
    final String safeName = rawName.isEmpty ? 'import.epub' : rawName;
    FileFormatValidator.rejectUnsupportedBookName(safeName);
    final String id = Book.idFromPath(safeName);
    final String ext = _normalizedBookExt(safeName);
    final String destPath = await _destPath(id, ext);

    final File dest = File(destPath);
    final IOSink sink = dest.openWrite();
    int written = 0;
    try {
      await for (final List<int> chunk in byteStream) {
        sink.add(chunk);
        written += chunk.length;
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (written == 0) {
      // 空文件不留在书架上，否则后续解析必失败且用户无从排查。
      if (await dest.exists()) await dest.delete();
      throw FileSystemException('文件内容为空，无法导入', safeName);
    }
    debugPrint('[Storage] 书籍字节流已落盘: $destPath ($written bytes)');

    return Book(
      id: id,
      filePath: destPath,
      title: p.basenameWithoutExtension(safeName),
      author: '',
      chapters: const <Chapter>[],
      importedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  String _normalizedBookExt(String filePath) {
    final String ext = p.extension(filePath).toLowerCase();
    // 支持的格式：保持原始扩展名
    if (<String>{
      '.epub',
      '.txt',
      '.mobi',
      '.azw',
      '.azw3',
      '.docx',
      '.rtf',
      '.html',
      '.htm',
      '.mhtml',
      '.mht',
    }.contains(ext)) {
      return ext;
    }
    // 未知格式：默认当 EPUB 处理
    return '.epub';
  }

  /// 私有目录下 `books/<id><ext>` 的目标路径（必要时创建目录）。
  Future<String> _destPath(String id, String ext) async {
    final Directory docs = await PathUtil.appDocumentsDir();
    final Directory booksDir = Directory(p.join(docs.path, 'books'));
    if (!await booksDir.exists()) await booksDir.create(recursive: true);
    return p.join(booksDir.path, '$id$ext');
  }
}
