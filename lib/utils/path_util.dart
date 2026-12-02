import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 路径工具类：统一使用 p.join，兼容 Android / iOS，严禁硬编码斜杠。
class PathUtil {
  PathUtil._();

  /// App 私有文档目录（导入的 EPUB 拷贝到这里，满足 iOS 沙盒要求）。
  static Future<Directory> appDocumentsDir() =>
      getApplicationDocumentsDirectory();

  /// TTS 缓存根目录（临时目录下）。
  static Future<Directory> ttsCacheDir({
    required String subDir,
  }) async {
    final Directory temp = await getTemporaryDirectory();
    final Directory dir = Directory(p.join(temp.path, 'tts_cache', subDir));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 判定路径是否为绝对路径（跨平台）。
  static bool isAbsolute(String path) => p.isAbsolute(path);

  /// 安全拼接：自动把相对路径锚定到基准目录。
  static String resolve({
    required String base,
    required String child,
  }) {
    if (p.isAbsolute(child)) return child;
    return p.join(base, child);
  }

  /// 从文件名生成安全标识（去除路径非法字符）。
  static String sanitize(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
}
