import 'package:epub_listener/models/tts_api_config.dart';
import 'package:epub_listener/services/online_tts_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TtsApiConfig 配置与序列化', () {
    test('默认本地模式且 JSON 往返一致', () {
      const TtsApiConfig config = TtsApiConfig(
        mode: TtsEngineMode.api,
        provider: TtsApiProvider.qwen,
        apiKey: 'sk-test-123',
      );

      expect(config.isApiMode, isTrue);
      expect(config.isApiReady, isTrue);

      final TtsApiConfig restored = TtsApiConfig.fromJson(config.toJson());
      expect(restored.mode, TtsEngineMode.api);
      expect(restored.provider, TtsApiProvider.qwen);
      expect(restored.apiKey, 'sk-test-123');
      expect(restored.model, TtsApiConfig.defaultQwenModel);
    });

    test('switchProvider 自动更新默认 URL / 模型 / 音色', () {
      const TtsApiConfig qwen = TtsApiConfig();
      final TtsApiConfig openai = qwen.switchProvider(TtsApiProvider.openai);

      expect(openai.provider, TtsApiProvider.openai);
      expect(openai.baseUrl, TtsApiConfig.defaultOpenAiUrl);
      expect(openai.model, TtsApiConfig.defaultOpenAiModel);
      expect(openai.voice, TtsApiConfig.defaultOpenAiVoice);

      final TtsApiConfig backToQwen =
          openai.switchProvider(TtsApiProvider.qwen);
      expect(backToQwen.baseUrl, TtsApiConfig.defaultQwenUrl);
      expect(backToQwen.model, TtsApiConfig.defaultQwenModel);
      expect(backToQwen.voice, TtsApiConfig.defaultQwenVoice);
    });

    test('缺少 API Key 时判定未就绪', () {
      const TtsApiConfig config = TtsApiConfig(mode: TtsEngineMode.api);
      expect(config.isApiReady, isFalse);
    });
  });

  group('OnlineTtsService 请求与响应解析', () {
    test('Qwen-TTS 请求体符合百炼多模态格式', () {
      const TtsApiConfig config = TtsApiConfig(
        mode: TtsEngineMode.api,
        provider: TtsApiProvider.qwen,
        apiKey: 'sk-qwen',
      );
      final Map<String, dynamic> body = OnlineTtsService.buildRequestBody(
        text: '你好世界',
        config: config,
      );

      expect(body['model'], 'qwen3-tts-flash');
      final Map<String, dynamic> input = body['input'] as Map<String, dynamic>;
      expect(input['text'], '你好世界');
      expect(input['voice'], 'Cherry');
      expect(input['language_type'], 'Chinese');
    });

    test('OpenAI 兼容请求体符合 /v1/audio/speech 格式', () {
      final TtsApiConfig config =
          const TtsApiConfig(mode: TtsEngineMode.api, apiKey: 'sk-oai')
              .switchProvider(TtsApiProvider.openai);
      final Map<String, dynamic> body = OnlineTtsService.buildRequestBody(
        text: 'Hello',
        config: config,
      );

      expect(body['model'], 'tts-1');
      expect(body['input'], 'Hello');
      expect(body['voice'], 'alloy');
      expect(body['response_format'], 'mp3');
    });

    test('正确提取百炼响应中的 output.audio.url', () {
      final String? url = OnlineTtsService.extractQwenAudioUrl(
        <String, dynamic>{
          'output': <String, dynamic>{
            'audio': <String, dynamic>{
              'url': 'https://dashscope.oss.aliyuncs.com/audio.wav',
            },
          },
        },
      );
      expect(url, 'https://dashscope.oss.aliyuncs.com/audio.wav');
      expect(OnlineTtsService.extractQwenAudioUrl(<String, dynamic>{}), isNull);
    });

    test('resolveEndpointUri 在 OpenAI 兼容模式下自动补全 /v1/audio/speech', () {
      const TtsApiConfig bareHost = TtsApiConfig(
        mode: TtsEngineMode.api,
        provider: TtsApiProvider.openai,
        baseUrl: 'http://1.2.3.4:38492',
        apiKey: 'my_secret_123456',
      );
      expect(
        OnlineTtsService.resolveEndpointUri(bareHost).toString(),
        'http://1.2.3.4:38492/v1/audio/speech',
      );

      final TtsApiConfig fullUrl = bareHost.copyWith(
        baseUrl: 'http://1.2.3.4:38492/v1/audio/speech',
      );
      expect(
        OnlineTtsService.resolveEndpointUri(fullUrl).toString(),
        'http://1.2.3.4:38492/v1/audio/speech',
      );
    });
  });
}
