import 'dart:io';

import 'package:path/path.dart' as p;

/// 书籍元数据模型。
///
/// 仅保存定位信息，章节正文按需从 EPUB 读取，避免整本书进内存。
class Book {
  Book({
    required this.id,
    required this.filePath,
    required this.title,
    required this.author,
    required this.chapters,
    this.importedAt,
  });

  /// 本地唯一 id（文件名哈希），用于 WAV 缓存与数据库主键。
  final String id;

  /// EPUB 在 App 私有目录内的绝对路径（iOS 沙盒适配后）。
  final String filePath;

  final String title;
  final String author;

  /// 扁平化章节列表。
  final List<Chapter> chapters;

  /// 导入时间（毫秒时间戳）。
  final int? importedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'filePath': filePath,
        'title': title,
        'author': author,
        'chapters': chapters.map((Chapter c) => c.toJson()).toList(),
        'importedAt': importedAt,
      };

  factory Book.fromJson(Map<String, dynamic> json) {
    return Book(
      id: json['id'] as String? ?? '',
      filePath: json['filePath'] as String? ?? '',
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? '',
      chapters: (json['chapters'] as List<dynamic>? ?? <dynamic>[])
          .map((dynamic e) => Chapter.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      importedAt: json['importedAt'] as int?,
    );
  }

  /// 用文件名（含扩展名）生成稳定 id，区分同名不同格式书籍。
  static String idFromPath(String path) =>
      p.basename(path).hashCode.toUnsigned(32).toRadixString(16);

  /// 文件是否仍然存在（书籍被外部删除时用于标记失效）。
  bool get fileExists => File(filePath).existsSync();
}

/// 章节索引模型（不含正文）。
class Chapter {
  Chapter({
    required this.index,
    required this.title,
    this.contentFileName,
    this.anchor,
    this.startOffset,
    this.endOffset,
  });

  final int index;
  final String title;
  final String? contentFileName;
  final String? anchor;
  final int? startOffset;
  final int? endOffset;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'title': title,
        'contentFileName': contentFileName,
        'anchor': anchor,
        'startOffset': startOffset,
        'endOffset': endOffset,
      };

  factory Chapter.fromJson(Map<String, dynamic> json) {
    return Chapter(
      index: json['index'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      contentFileName: json['contentFileName'] as String?,
      anchor: json['anchor'] as String?,
      startOffset: json['startOffset'] as int?,
      endOffset: json['endOffset'] as int?,
    );
  }
}

/// 单句模型：播放页高亮与 TTS 调度的原子单位。
class Sentence {
  Sentence({
    required this.index,
    required this.text,
    required this.chapterIndex,
  });

  final int index;
  final String text;
  final int chapterIndex;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'text': text,
        'chapterIndex': chapterIndex,
      };

  factory Sentence.fromJson(Map<String, dynamic> json) {
    return Sentence(
      index: json['index'] as int? ?? 0,
      text: json['text'] as String? ?? '',
      chapterIndex: json['chapterIndex'] as int? ?? 0,
    );
  }
}
