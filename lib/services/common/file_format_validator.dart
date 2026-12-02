import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 文件格式验证器
///
/// 通过魔数（Magic Number）和文件结构验证文件格式，
/// 防止仅依赖扩展名导致的格式误判。
class FileFormatValidator {
  /// 验证 ZIP 格式（EPUB, DOCX）
  ///
  /// ZIP 文件头魔数：50 4B 03 04 或 50 4B 05 06 或 50 4B 07 08
  static bool isValidZip(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07) &&
        (bytes[3] == 0x04 || bytes[3] == 0x06 || bytes[3] == 0x08);
  }

  /// 验证 MOBI 格式
  ///
  /// MOBI 基于 PalmDB (PDB) 格式：
  /// - 偏移 60-63: "BOOK" 类型标识
  /// - 偏移 64-67: "MOBI" 或 "RBMO" 创建者标识
  static bool isValidMobi(Uint8List bytes) {
    if (bytes.length < 68) return false;

    // 检查 PDB 类型标识
    final String type = String.fromCharCodes(bytes.sublist(60, 64));
    if (type != 'BOOK') return false;

    // 检查创建者标识
    final String creator = String.fromCharCodes(bytes.sublist(64, 68));
    return creator == 'MOBI' || creator == 'RBMO';
  }

  /// 验证 PDF 格式
  ///
  /// PDF 文件头：%PDF-
  static bool isValidPdf(Uint8List bytes) {
    return bytes.length >= 5 &&
        bytes[0] == 0x25 && // %
        bytes[1] == 0x50 && // P
        bytes[2] == 0x44 && // D
        bytes[3] == 0x46 && // F
        bytes[4] == 0x2D; // -
  }

  /// 验证 RTF 格式
  ///
  /// RTF 文件头：{\rtf
  static bool isValidRtf(Uint8List bytes) {
    return bytes.length >= 5 &&
        bytes[0] == 0x7B && // {
        bytes[1] == 0x5C && // \
        bytes[2] == 0x72 && // r
        bytes[3] == 0x74 && // t
        bytes[4] == 0x66; // f
  }

  /// 自动检测文件格式
  ///
  /// 返回检测到的格式扩展名（如 'epub', 'mobi', 'pdf' 等），
  /// 如果无法识别则返回 null。
  static Future<String?> detectFormat(String filePath) async {
    final File file = File(filePath);
    if (!await file.exists()) return null;

    // 读取文件头（前 1024 字节足够判断大部分格式）
    final RandomAccessFile raf = await file.open(mode: FileMode.read);
    try {
      final int fileSize = await raf.length();
      final int readSize = fileSize < 1024 ? fileSize : 1024;
      final Uint8List bytes = await raf.read(readSize);

      // 检查 ZIP 格式（EPUB/DOCX）
      if (isValidZip(bytes)) {
        return await _detectZipType(filePath, bytes);
      }

      // 检查 PDF
      if (isValidPdf(bytes)) {
        return 'pdf';
      }

      // 检查 MOBI
      if (isValidMobi(bytes)) {
        return 'mobi';
      }

      // 检查 RTF
      if (isValidRtf(bytes)) {
        return 'rtf';
      }

      // 检查 HTML（简单判断）
      if (_looksLikeHtml(bytes)) {
        return 'html';
      }

      // 默认当作 TXT
      return 'txt';
    } finally {
      await raf.close();
    }
  }

  /// 区分 ZIP 类型（EPUB 或 DOCX）
  static Future<String?> _detectZipType(
    String filePath,
    Uint8List headerBytes,
  ) async {
    try {
      // 读取更多字节用于解压
      final File file = File(filePath);
      final int fileSize = await file.length();
      final int readSize = fileSize < 64 * 1024 ? fileSize : 64 * 1024;
      final Uint8List bytes = await file.openRead(0, readSize).expand(
        (List<int> chunk) => chunk,
      ).toList().then((List<int> list) => Uint8List.fromList(list));

      final Archive archive = ZipDecoder().decodeBytes(bytes, verify: false);

      // EPUB 特征：包含 mimetype 或 META-INF/container.xml
      if (archive.findFile('mimetype') != null ||
          archive.findFile('META-INF/container.xml') != null) {
        return 'epub';
      }

      // DOCX 特征：包含 word/document.xml
      if (archive.findFile('word/document.xml') != null) {
        return 'docx';
      }

      // 无法识别的 ZIP，默认当 EPUB 处理
      return 'epub';
    } catch (_) {
      // 解压失败，默认当 EPUB 处理
      return 'epub';
    }
  }

  /// 简单判断是否为 HTML
  static bool _looksLikeHtml(Uint8List bytes) {
    if (bytes.length < 15) return false;

    final String start = String.fromCharCodes(bytes.sublist(0, 15))
        .toLowerCase()
        .trim();

    return start.startsWith('<!doctype html') ||
        start.startsWith('<html') ||
        start.startsWith('<?xml');
  }
}
