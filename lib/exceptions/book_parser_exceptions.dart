/// 书籍解析相关异常定义
///
/// 提供用户友好的错误信息和技术细节
library;

/// 书籍解析异常基类
class BookParserException implements Exception {
  const BookParserException({
    required this.userMessage,
    required this.filePath,
    this.technicalDetail,
    this.suggestedAction,
    this.originalException,
  });

  /// 用户友好的错误信息
  final String userMessage;

  /// 文件路径
  final String filePath;

  /// 技术细节（供调试使用）
  final String? technicalDetail;

  /// 建议的解决方案
  final String? suggestedAction;

  /// 原始异常
  final Exception? originalException;

  @override
  String toString() {
    final StringBuffer buffer = StringBuffer();
    buffer.writeln(userMessage);
    buffer.writeln('文件: $filePath');

    if (technicalDetail != null) {
      buffer.writeln('详细信息: $technicalDetail');
    }

    if (suggestedAction != null) {
      buffer.writeln('建议: $suggestedAction');
    }

    return buffer.toString();
  }
}

/// 文件格式无效异常
class InvalidFormatException extends BookParserException {
  const InvalidFormatException({
    required super.filePath,
    required String message,
    this.expectedFormat,
    this.actualFormat,
    super.technicalDetail,
    super.originalException,
  }) : super(
          userMessage: message,
          suggestedAction: '请确认文件格式是否正确，或尝试用其他软件重新保存',
        );

  /// 期望的文件格式
  final String? expectedFormat;

  /// 实际检测到的格式
  final String? actualFormat;

  @override
  String toString() {
    final StringBuffer buffer = StringBuffer(super.toString());

    if (expectedFormat != null && actualFormat != null) {
      buffer.writeln('期望格式: $expectedFormat');
      buffer.writeln('实际格式: $actualFormat');
    }

    return buffer.toString();
  }
}

/// 章节未找到异常
class ChapterNotFoundException extends BookParserException {
  const ChapterNotFoundException({
    required super.filePath,
    required this.chapterIndex,
    required this.totalChapters,
  }) : super(
          userMessage: '无法找到章节 ${chapterIndex + 1}/$totalChapters',
          suggestedAction: '尝试重新导入此书',
        );

  /// 请求的章节索引
  final int chapterIndex;

  /// 总章节数
  final int totalChapters;
}

/// 文件过大异常
class FileTooLargeException extends BookParserException {
  const FileTooLargeException({
    required super.filePath,
    required this.fileSize,
    required this.maxSize,
  }) : super(
          userMessage: '文件过大，无法导入',
          technicalDetail:
              '文件大小: ${fileSize ~/ 1024 ~/ 1024}MB, 最大支持: ${maxSize ~/ 1024 ~/ 1024}MB',
          suggestedAction: '尝试将文件拆分为多个较小的文件',
        );

  /// 文件大小（字节）
  final int fileSize;

  /// 最大支持大小（字节）
  final int maxSize;
}
