/// TTS 朗读引擎模式：本地 Matcha（极速中英，默认）或外接在线 API。
enum TtsEngineMode {
  matcha,
  api,
}

/// 在线 TTS 接口协议。
enum TtsApiProvider {
  /// 阿里云百炼 Qwen-TTS（POST JSON → 返回音频 URL 下载）。
  qwen,

  /// OpenAI `/v1/audio/speech` 兼容格式（POST JSON → 直接返回音频流）。
  openai,
}

/// 外接在线 TTS API 配置。
class TtsApiConfig {
  const TtsApiConfig({
    this.mode = TtsEngineMode.matcha,
    this.provider = TtsApiProvider.qwen,
    this.baseUrl = defaultQwenUrl,
    this.apiKey = '',
    this.model = defaultQwenModel,
    this.voice = defaultQwenVoice,
  });

  static const String defaultQwenUrl =
      'https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation';
  static const String defaultQwenModel = 'qwen3-tts-flash';
  static const String defaultQwenVoice = 'Cherry';

  static const String defaultOpenAiUrl =
      'https://api.openai.com/v1/audio/speech';
  static const String defaultOpenAiModel = 'tts-1';
  static const String defaultOpenAiVoice = 'alloy';

  final TtsEngineMode mode;
  final TtsApiProvider provider;
  final String baseUrl;
  final String apiKey;
  final String model;
  final String voice;

  bool get isApiMode => mode == TtsEngineMode.api;
  bool get isMatchaMode => mode == TtsEngineMode.matcha;

  bool get isApiReady =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      voice.trim().isNotEmpty;

  TtsApiConfig copyWith({
    TtsEngineMode? mode,
    TtsApiProvider? provider,
    String? baseUrl,
    String? apiKey,
    String? model,
    String? voice,
  }) {
    return TtsApiConfig(
      mode: mode ?? this.mode,
      provider: provider ?? this.provider,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      voice: voice ?? this.voice,
    );
  }

  /// 切换协议时若字段仍为旧协议默认值，则自动替换为新协议默认值。
  TtsApiConfig switchProvider(TtsApiProvider next) {
    if (next == provider) return this;
    if (next == TtsApiProvider.qwen) {
      return copyWith(
        provider: next,
        baseUrl: baseUrl == defaultOpenAiUrl || baseUrl.trim().isEmpty
            ? defaultQwenUrl
            : baseUrl,
        model: model == defaultOpenAiModel || model.trim().isEmpty
            ? defaultQwenModel
            : model,
        voice: voice == defaultOpenAiVoice || voice.trim().isEmpty
            ? defaultQwenVoice
            : voice,
      );
    }
    return copyWith(
      provider: next,
      baseUrl: baseUrl == defaultQwenUrl || baseUrl.trim().isEmpty
          ? defaultOpenAiUrl
          : baseUrl,
      model: model == defaultQwenModel || model.trim().isEmpty
          ? defaultOpenAiModel
          : model,
      voice: voice == defaultQwenVoice || voice.trim().isEmpty
          ? defaultOpenAiVoice
          : voice,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mode': mode.name,
        'provider': provider.name,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'voice': voice,
      };

  factory TtsApiConfig.fromJson(Map<String, dynamic> json) {
    final String modeName = json['mode'] as String? ?? 'matcha';
    final String providerName = json['provider'] as String? ?? 'qwen';
    // 旧版本持久化过 local / kokoro / vits / moss / zipvoice，启动时平滑迁移到 matcha 默认引擎。
    final TtsEngineMode resolvedMode = (modeName == 'local' ||
            modeName == 'kokoro' ||
            modeName == 'vits' ||
            modeName == 'moss' ||
            modeName == 'zipvoice')
        ? TtsEngineMode.matcha
        : TtsEngineMode.values.firstWhere(
            (TtsEngineMode e) => e.name == modeName,
            orElse: () => TtsEngineMode.matcha,
          );
    return TtsApiConfig(
      mode: resolvedMode,
      provider: TtsApiProvider.values.firstWhere(
        (TtsApiProvider e) => e.name == providerName,
        orElse: () => TtsApiProvider.qwen,
      ),
      baseUrl: json['baseUrl'] as String? ?? defaultQwenUrl,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? defaultQwenModel,
      voice: json['voice'] as String? ?? defaultQwenVoice,
    );
  }
}
