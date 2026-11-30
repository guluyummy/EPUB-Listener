import 'dart:io';

import 'package:path/path.dart' as p;

/// 本地离线 TTS 模型目录配置（Matcha）。
class KokoroModelConfig {
  const KokoroModelConfig({
    required this.modelDir,
    this.speakerId = defaultSpeakerId,
    this.speed = 1.0,
    this.numThreads = defaultNumThreads,
    this.language = '',
    this.engineType = 'matcha',
    this.matchaDir = '',
  });

  /// 默认推理线程数（4 核匹配主流大小核处理器的物理大核数）。
  static const int defaultNumThreads = 4;

  /// 默认音色编号（0 在 Matcha 下安全有效）。
  static const int defaultSpeakerId = 0;

  final String modelDir;
  final int speakerId;
  final double speed;
  final int numThreads;
  final String language;
  final String engineType;
  final String matchaDir;

  bool get isMatcha => true;

  /// 兼容旧常量。
  static const String dataDirName = 'espeak-ng-data';

  /// Matcha 必需的核心文件。
  static const List<String> matchaRequiredFiles = <String>[
    'model-steps-3.onnx',
    'vocos-16khz-univ.onnx',
    'tokens.txt',
    'lexicon.txt',
  ];

  /// Matcha 中文文本正则化规则文件。
  static const List<String> ruleFstNames = <String>[
    'date-zh.fst',
    'number-zh.fst',
    'phone-zh.fst',
  ];

  String get effectiveMatchaDir => matchaDir.isNotEmpty ? matchaDir : modelDir;

  String get matchaAcousticModelPath =>
      p.join(effectiveMatchaDir, 'model-steps-3.onnx');
  String get matchaVocoderPath =>
      p.join(effectiveMatchaDir, 'vocos-16khz-univ.onnx');
  String get matchaTokensPath => p.join(effectiveMatchaDir, 'tokens.txt');
  String get matchaLexiconPath => p.join(effectiveMatchaDir, 'lexicon.txt');
  String get matchaDataDir => p.join(effectiveMatchaDir, dataDirName);

  /// 校验 Matcha 目录文件是否齐全。
  static bool isMatchaReady(String dir) {
    if (dir.isEmpty || !Directory(dir).existsSync()) return false;
    for (final String name in matchaRequiredFiles) {
      if (!File(p.join(dir, name)).existsSync()) return false;
    }
    return Directory(p.join(dir, dataDirName)).existsSync();
  }

  /// 解析中文文本正则化规则，返回逗号拼接的绝对路径。
  String resolveRuleFsts([String? baseDir]) {
    final String dir = baseDir ?? effectiveMatchaDir;
    final List<String> paths = <String>[];
    for (final String name in ruleFstNames) {
      final String path = p.join(dir, name);
      if (File(path).existsSync()) paths.add(path);
    }
    if (paths.isEmpty) return '';
    return paths.join(',');
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'modelDir': modelDir,
        'speakerId': speakerId,
        'speed': speed,
        'numThreads': numThreads,
        'language': language,
        'engineType': engineType,
        'matchaDir': matchaDir,
      };

  factory KokoroModelConfig.fromMap(Map<String, dynamic> map) {
    return KokoroModelConfig(
      modelDir: map['modelDir'] as String? ?? '',
      speakerId: map['speakerId'] as int? ?? defaultSpeakerId,
      speed: (map['speed'] as num?)?.toDouble() ?? 1.0,
      numThreads: map['numThreads'] as int? ?? defaultNumThreads,
      language: map['language'] as String? ?? '',
      engineType: 'matcha',
      matchaDir: map['matchaDir'] as String? ?? '',
    );
  }

  /// 返回缺失的文件/目录名。
  List<String> missingFiles() {
    final String dir = effectiveMatchaDir;
    if (dir.isEmpty || !Directory(dir).existsSync()) {
      return <String>[...matchaRequiredFiles, dataDirName];
    }
    final List<String> missing = <String>[];
    for (final String name in matchaRequiredFiles) {
      if (!File(p.join(dir, name)).existsSync()) missing.add(name);
    }
    if (!Directory(p.join(dir, dataDirName)).existsSync()) {
      missing.add(dataDirName);
    }
    return List<String>.unmodifiable(missing);
  }

  bool get isReady => missingFiles().isEmpty;
}
