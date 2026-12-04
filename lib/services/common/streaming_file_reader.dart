import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../exceptions/book_parser_exceptions.dart';

/// 流式文件读取器
///
/// 提供安全的文件读取功能，包含文件大小限制和内存优化。
class StreamingFileReader {
  /// 单次读取块大小（1MB）
  static const int chunkSize = 1024 * 1024;

  /// 默认文本文件最大大小（50MB）
  static const int defaultMaxTextSize = 50 * 1024 * 1024;

  /// 默认二进制文件最大大小（100MB）
  static const int defaultMaxBinarySize = 100 * 1024 * 1024;

  /// 读取文本文件（带编码检测）
  ///
  /// 参数：
  /// - [filePath]: 文件路径
  /// - [encoding]: 文本编码（默认 UTF-8）
  /// - [maxSize]: 最大文件大小（默认 50MB）
  ///
  /// 返回：文件内容字符串
  ///
  /// 抛出：
  /// - [FileSystemException]: 文件不存在或无读取权限
  /// - [FileTooLargeException]: 文件超过大小限制
  static Future<String> readTextFile(
    String filePath, {
    Encoding encoding = utf8,
    int maxSize = defaultMaxTextSize,
  }) async {
    final File file = File(filePath);

    if (!await file.exists()) {
      throw FileSystemException('文件不存在', filePath);
    }

    final int fileSize = await file.length();
    if (fileSize > maxSize) {
      throw FileTooLargeException(
        filePath: filePath,
        fileSize: fileSize,
        maxSize: maxSize,
      );
    }

    // 小文件直接读取
    if (fileSize < chunkSize) {
      final Uint8List bytes = await file.readAsBytes();
      return encoding.decode(bytes);
    }

    // 大文件流式读取
    final StringBuffer buffer = StringBuffer();
    final Stream<List<int>> stream = file.openRead();

    await for (final List<int> chunk in stream) {
      buffer.write(encoding.decode(chunk));
    }

    return buffer.toString();
  }

  /// 读取二进制文件
  ///
  /// 参数：
  /// - [filePath]: 文件路径
  /// - [maxSize]: 最大文件大小（默认 100MB）
  ///
  /// 返回：文件内容字节数组
  ///
  /// 抛出：
  /// - [FileSystemException]: 文件不存在或无读取权限
  /// - [FileTooLargeException]: 文件超过大小限制
  static Future<Uint8List> readBinaryFile(
    String filePath, {
    int maxSize = defaultMaxBinarySize,
  }) async {
    final File file = File(filePath);

    if (!await file.exists()) {
      throw FileSystemException('文件不存在', filePath);
    }

    final int fileSize = await file.length();
    if (fileSize > maxSize) {
      throw FileTooLargeException(
        filePath: filePath,
        fileSize: fileSize,
        maxSize: maxSize,
      );
    }

    return await file.readAsBytes();
  }

  /// 检查文件大小是否在限制内
  ///
  /// 参数：
  /// - [filePath]: 文件路径
  /// - [maxSize]: 最大文件大小（字节）
  ///
  /// 返回：是否在限制内
  static Future<bool> checkFileSize(String filePath, int maxSize) async {
    final File file = File(filePath);

    if (!await file.exists()) {
      return false;
    }

    final int fileSize = await file.length();
    return fileSize <= maxSize;
  }

  /// 获取文件大小（友好格式）
  ///
  /// 返回格式如 "1.5 MB"、"500 KB" 等
  static Future<String> getFileSizeFormatted(String filePath) async {
    final File file = File(filePath);

    if (!await file.exists()) {
      return '未知';
    }

    final int bytes = await file.length();

    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    } else {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
    }
  }
}
