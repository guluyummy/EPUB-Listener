import 'package:flutter/foundation.dart';

import 'kokoro_model_config.dart';
import 'tts_api_config.dart';

/// 本地推理引擎选择与目录状态的单一事实源（Immutable Value Object）。
///
/// 收敛原本分散在 `AppState` 中的 `_modelDir` / `_matchaDir` / `_ttsReady`，
/// 避免多处手工同步导致目录与模式错配。
@immutable
class EngineSelection {
  const EngineSelection({
    this.mode = TtsEngineMode.matcha,
    this.customDir,
    this.matchaDir,
    this.ttsReady = false,
  });

  final TtsEngineMode mode;
  final String? customDir;
  final String? matchaDir;
  final bool ttsReady;

  /// 按目标模式解析应使用的模型目录。
  String? dirForMode(TtsEngineMode targetMode) {
    switch (targetMode) {
      case TtsEngineMode.matcha:
        return _firstNonEmpty(<String?>[matchaDir, customDir]);
      case TtsEngineMode.api:
        return null;
    }
  }

  /// 当前激活的本地模型目录（优先匹配当前模式，再兜底已就绪目录）。
  String? get activeDir => _firstNonEmpty(<String?>[
        dirForMode(mode),
        matchaDir,
        customDir,
      ]);

  /// 根据当前模式与可用目录构建 [KokoroModelConfig]，无可用目录时返回 `null`。
  KokoroModelConfig? buildConfig({
    required int numThreads,
    String? overrideDir,
  }) {
    final String? targetDir = _firstNonEmpty(<String?>[overrideDir, activeDir]);
    if (targetDir == null) return null;

    return KokoroModelConfig(
      modelDir: targetDir,
      numThreads: numThreads,
      engineType: 'matcha',
      matchaDir: _firstNonEmpty(<String?>[matchaDir, targetDir])!,
    );
  }

  EngineSelection copyWith({
    TtsEngineMode? mode,
    String? customDir,
    String? matchaDir,
    bool? ttsReady,
    bool clearCustomDir = false,
  }) {
    return EngineSelection(
      mode: mode ?? this.mode,
      customDir: clearCustomDir ? null : (customDir ?? this.customDir),
      matchaDir: matchaDir ?? this.matchaDir,
      ttsReady: ttsReady ?? this.ttsReady,
    );
  }

  static String? _firstNonEmpty(List<String?> candidates) {
    for (final String? value in candidates) {
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EngineSelection &&
        other.mode == mode &&
        other.customDir == customDir &&
        other.matchaDir == matchaDir &&
        other.ttsReady == ttsReady;
  }

  @override
  int get hashCode => Object.hash(mode, customDir, matchaDir, ttsReady);
}
