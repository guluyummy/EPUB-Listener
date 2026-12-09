import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/kokoro_model_config.dart';

/// 内置模型安装器。
///
/// APK 里带着 Kokoro-82M int8 全套文件（约 192MB），但 sherpa-onnx 的原生侧
/// 只能读**真实文件路径**，读不了 APK 内的 asset。因此在首次启动时把 asset
/// 逐个复制到 App 私有目录，再把该目录交给 [KokoroModelConfig]。
///
/// 只复制一次：私有目录里写版本标记文件，版本一致就直接复用，
/// 避免每次冷启动都重新搬运 192MB。
class BundledModelService {
  BundledModelService._();

  /// assets 中的模型根目录（与 pubspec.yaml 声明保持一致）。
  static const String matchaAssetPrefix = 'assets/models/matcha';

  /// 内置模型版本号：换模型包时改这里，会触发重新安装。
  static const String matchaBundledVersion =
      'matcha-icefall-zh-en+vocos16k+official-espeak+enlex+v2';

  static const String _markerName = '.bundled_version';

  /// 返回纯 ASCII 友好的模型根目录（Windows 优先 `%LOCALAPPDATA%\epub_listener_models`）。
  static Future<Directory> modelsRootDir() async {
    if (!kIsWeb && Platform.isWindows) {
      final String? localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        final Directory dir =
            Directory(p.join(localAppData, 'epub_listener_models'));
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      }
    }
    final Directory support = await getApplicationSupportDirectory();
    final Directory dir =
        Directory(p.join(support.path, 'epub_listener_models'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 若内置了 Matcha 模型则确保其已落地到纯英文私有目录，返回可用目录路径。
  static Future<String?> installMatchaIfBundled({
    void Function(int done, int total)? onProgress,
  }) {
    return _installBundle(
      assetPrefix: matchaAssetPrefix,
      folderName: 'matcha',
      version: matchaBundledVersion,
      onProgress: onProgress,
    );
  }

  static Future<String?> _installBundle({
    required String assetPrefix,
    required String folderName,
    required String version,
    void Function(int done, int total)? onProgress,
  }) async {
    final AssetManifest manifest =
        await AssetManifest.loadFromAssetBundle(rootBundle);
    final List<String> assets = manifest
        .listAssets()
        .where((String asset) => asset.startsWith('$assetPrefix/'))
        .toList(growable: false);
    if (assets.isEmpty) {
      debugPrint('[Bundled] 未发现内置模型 asset ($assetPrefix)，跳过');
      return null;
    }

    final Directory root = await modelsRootDir();
    final Directory target = Directory(p.join(root.path, folderName));
    final File marker = File(p.join(target.path, _markerName));

    if (await marker.exists()) {
      final String installed = (await marker.readAsString()).trim();
      final bool extraOk = switch (folderName) {
        'matcha' => KokoroModelConfig.isMatchaReady(target.path) &&
            await File(p.join(target.path, 'espeak-ng-data', 'phontab'))
                .exists(),
        _ => true,
      };
      if (installed == version && extraOk) {
        debugPrint('[Bundled] 内置模型已安装，复用: ${target.path}');
        return target.path;
      }
      debugPrint(
        '[Bundled] 内置模型版本变化或文件不完整（$installed → $version），重新安装',
      );
    }

    final int start = DateTime.now().millisecondsSinceEpoch;
    debugPrint('[Bundled] 开始安装内置模型: ${assets.length} 个文件 → ${target.path}');

    // 预先去重创建目录，避免 350+ 小文件重复 mkdir 系统调用。
    final Set<String> createdDirs = <String>{};
    for (final String asset in assets) {
      final String relative = asset.substring(assetPrefix.length + 1);
      final String parentPath = p.dirname(p.join(target.path, relative));
      if (createdDirs.add(parentPath)) {
        await Directory(parentPath).create(recursive: true);
      }
    }

    // 分批并发写入（每批 8 个文件），大幅缩短首次启动模型解压耗时同时控制内存峰值。
    const int batchSize = 8;
    int copied = 0;
    for (int i = 0; i < assets.length; i += batchSize) {
      final int end =
          (i + batchSize < assets.length) ? i + batchSize : assets.length;
      final List<String> batch = assets.sublist(i, end);
      await Future.wait(
        batch.map((String asset) async {
          final String relative = asset.substring(assetPrefix.length + 1);
          final File dest = File(p.join(target.path, relative));
          final ByteData data = await rootBundle.load(asset);
          await dest.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: false,
          );
        }),
      );

      copied += batch.length;
      if (assets.length <= 20 || copied % 24 == 0 || copied == assets.length) {
        debugPrint('[Bundled] 已复制 $copied/${assets.length}');
        onProgress?.call(copied, assets.length);
      }
    }

    await marker.writeAsString(version);
    debugPrint(
      '[Bundled] $folderName 安装完成，耗时 ${DateTime.now().millisecondsSinceEpoch - start} ms',
    );
    return target.path;
  }
}
