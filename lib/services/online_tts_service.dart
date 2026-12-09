import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/tts_api_config.dart';
import 'wav_cache_naming.dart';
import 'tts_types.dart';

/// 在线 API TTS 合成服务（支持阿里云百炼 Qwen-TTS 与 OpenAI 兼容格式）。
class OnlineTtsService {
  OnlineTtsService({HttpClient? httpClient})
      : _client = httpClient ?? _defaultClient();

  final HttpClient _client;
  final Set<HttpClientRequest> _activeRequests = <HttpClientRequest>{};
  int _cancelEpoch = 0;

  /// 中断当前所有进行中的在线 TTS HTTP 请求（切段/跳段抢占时调用）。
  void cancelInFlight() {
    _cancelEpoch++;
    for (final HttpClientRequest req in _activeRequests.toList()) {
      try {
        req.abort();
      } catch (_) {}
    }
    _activeRequests.clear();
  }

  static HttpClient _defaultClient() {
    final HttpClient client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    return client;
  }

  /// 标准化接口地址：OpenAI 兼容模式下若只填了 `http://host:port`，自动补全 `/v1/audio/speech`。
  static Uri resolveEndpointUri(TtsApiConfig config) {
    final String raw = config.baseUrl.trim();
    final Uri uri = Uri.parse(raw);
    if (config.provider == TtsApiProvider.openai &&
        (uri.path.isEmpty || uri.path == '/')) {
      return uri.replace(path: '/v1/audio/speech');
    }
    return uri;
  }

  /// 在线音频缓存格式版本。
  ///
  /// 重要：网关会把 App 填写的 model / voice 改写成服务端实际模型与音色，
  /// 导致缓存键无法反映真正用于合成的配置。换模型/音色或修复编码问题后，
  /// 旧缓存仍会被命中，用户听到的还是旧音频（历史遗留的流式残缺 MP3 更会
  /// 直接表现为段落尾句被吞）。改动影响音频内容的逻辑时必须 bump 此版本。
  static const String cacheFormatVersion = 'v6-zonos3-fastchunk';

  static AudioCacheProfile cacheProfile(TtsApiConfig config) => (
        engine: 'api',
        speaker: 0,
        speed: 1.0,
        variant: <String>[
          cacheFormatVersion,
          config.provider.name,
          resolveEndpointUri(config).toString(),
          config.model.trim(),
          config.voice.trim(),
        ],
        extension: config.provider == TtsApiProvider.qwen ? 'wav' : 'mp3',
      );

  static Future<String> cachePathFor({
    required String text,
    required TtsApiConfig config,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
  }) async {
    final AudioCacheProfile profile = cacheProfile(config);
    final Directory dir = await WavCacheNaming.directory();
    return p.join(
      dir.path,
      WavCacheNaming.fileNameOf(
        bookId: bookId,
        chapterIndex: chapterIndex,
        sentenceIndex: sentenceIndex,
        text: text,
        profile: profile,
      ),
    );
  }

  /// 构造不同协议对应的请求体（抽取为纯函数便于单测）。
  static Map<String, dynamic> buildRequestBody({
    required String text,
    required TtsApiConfig config,
    bool stream = false,
    double streamingInterval = 0.5,
  }) {
    if (config.provider == TtsApiProvider.qwen) {
      return <String, dynamic>{
        'model': config.model.trim(),
        'input': <String, dynamic>{
          'text': text,
          'voice': config.voice.trim(),
          'language_type': 'Chinese',
        },
      };
    }
    return <String, dynamic>{
      'model': config.model.trim(),
      'input': text,
      'voice': config.voice.trim(),
      'response_format': 'mp3',
      if (stream) 'stream': true,
      if (stream) 'streaming_interval': streamingInterval,
    };
  }

  /// 从 Qwen-TTS JSON 响应中提取音频下载 URL。
  static String? extractQwenAudioUrl(Map<String, dynamic> json) {
    final Object? output = json['output'];
    if (output is! Map<String, dynamic>) return null;
    final Object? audio = output['audio'];
    if (audio is! Map<String, dynamic>) return null;
    final Object? url = audio['url'];
    if (url is String && url.trim().isNotEmpty) return url.trim();
    return null;
  }

  /// 合成一句并落盘，返回可交给 just_audio 播放的本地路径。
  Future<String> synthesizeToFile({
    required String text,
    required TtsApiConfig config,
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    bool highPriority = false,
  }) async {
    if (!config.isApiReady) {
      throw StateError('在线 TTS 配置不完整，请先填写接口地址、API Key、模型与音色');
    }

    final String path = await cachePathFor(
      text: text,
      config: config,
      bookId: bookId,
      chapterIndex: chapterIndex,
      sentenceIndex: sentenceIndex,
    );
    final String? cached = await WavCacheNaming.findAudio(
      path,
      allowAlternate: true,
    );
    if (cached != null) return cached;

    final Uri uri = resolveEndpointUri(config);
    final List<int> audioBytes = await _requestAudioBytes(
      uri: uri,
      text: text,
      config: config,
      highPriority: highPriority,
    );

    final bool isWav = _looksLikeWav(audioBytes);
    if (!isWav && !_mp3LooksComplete(audioBytes)) {
      // 抢占/取消可能让服务端返回被截断的 MP3。绝不能把它写进缓存，
      // 否则下次命中就是永久性的「段落尾句吞字」。抛错交由上层重试。
      throw const FormatException('在线 TTS 返回的 MP3 不完整，已丢弃并重试');
    }
    final File outFile = File(p.setExtension(path, isWav ? '.wav' : '.mp3'));
    await WavCacheNaming.writeAudio(outFile, audioBytes);
    debugPrint(
      '[OnlineTTS] 音频已写入: ${outFile.path} (${audioBytes.length} bytes)',
    );
    return outFile.path;
  }

  /// 测试在线 TTS 接口连通性与 Bearer Token 鉴权，返回收到的音频字节数。
  Future<int> testConnection(TtsApiConfig config) async {
    if (!config.isApiReady) {
      throw StateError('在线 TTS 配置不完整，请先填写接口地址、API Key、模型与音色');
    }
    if (config.provider == TtsApiProvider.openai) {
      final Stream<List<int>> stream = await openAudioStream(
        text: '测试连接',
        config: config,
      );
      int received = 0;
      await for (final List<int> chunk in stream) {
        received += chunk.length;
        break;
      }
      cancelInFlight();
      if (received <= 0) {
        throw const FormatException('在线 TTS 返回音频内容为空');
      }
      return received;
    }
    final Uri uri = resolveEndpointUri(config);
    final List<int> bytes = await _requestAudioBytes(
      uri: uri,
      text: '测试连接',
      config: config,
      highPriority: true,
    );
    return bytes.length;
  }

  /// 打开在线 TTS 的流式音频响应。
  ///
  /// 仅支持 OpenAI 兼容协议：服务端返回连续 MP3 分块，调用方可以边收边播。
  Future<Stream<List<int>>> openAudioStream({
    required String text,
    required TtsApiConfig config,
  }) async {
    if (!config.isApiReady) {
      throw StateError('在线 TTS 配置不完整，请先填写接口地址、API Key、模型与音色');
    }
    if (config.provider != TtsApiProvider.openai) {
      throw StateError('当前协议不支持流式音频');
    }

    final Uri uri = resolveEndpointUri(config);
    final int epoch = _cancelEpoch;
    final HttpClientRequest request = await _client.postUrl(uri);
    _activeRequests.add(request);
    try {
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${config.apiKey.trim()}',
      );
      request.headers.set('X-TTS-Priority', 'current');
      request.add(
        utf8.encode(
          jsonEncode(
            buildRequestBody(text: text, config: config, stream: true),
          ),
        ),
      );

      final HttpClientResponse response = await request.close().timeout(
            const Duration(seconds: 90),
          );
      if (epoch != _cancelEpoch) {
        throw const TtsCancelledException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final List<int> bodyBytes = await _readResponseBytes(response);
        final String errText = utf8.decode(bodyBytes, allowMalformed: true);
        throw HttpException(
          'API 请求失败 (${response.statusCode}): ${_truncate(errText)}',
          uri: uri,
        );
      }
      return _responseStream(response, epoch, request);
    } catch (_) {
      _activeRequests.remove(request);
      rethrow;
    }
  }

  Stream<List<int>> _responseStream(
    HttpClientResponse response,
    int epoch,
    HttpClientRequest request,
  ) async* {
    try {
      await for (final List<int> chunk in response) {
        if (epoch != _cancelEpoch) {
          throw const TtsCancelledException();
        }
        yield chunk;
      }
    } finally {
      _activeRequests.remove(request);
    }
  }

  Future<List<int>> _requestAudioBytes({
    required Uri uri,
    required String text,
    required TtsApiConfig config,
    bool highPriority = false,
  }) async {
    final int epoch = _cancelEpoch;
    final HttpClientRequest request = await _client.postUrl(uri);
    _activeRequests.add(request);
    try {
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${config.apiKey.trim()}',
      );
      if (highPriority) {
        request.headers.set('X-TTS-Priority', 'current');
      }
      request.add(
        utf8.encode(
          jsonEncode(
            buildRequestBody(
              text: text,
              config: config,
              stream: false,
            ),
          ),
        ),
      );

      final HttpClientResponse response = await request.close().timeout(
            const Duration(seconds: 90),
          );
      if (epoch != _cancelEpoch) {
        throw const TtsCancelledException();
      }

      final List<int> bodyBytes = await _readResponseBytes(response);
      if (epoch != _cancelEpoch) {
        throw const TtsCancelledException();
      }
      if (response.statusCode == HttpStatus.unauthorized) {
        throw HttpException(
          'API Key 校验失败 (401 Unauthorized)，请检查密码是否与服务端一致',
          uri: uri,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final String errText = utf8.decode(bodyBytes, allowMalformed: true);
        throw HttpException(
          'API 请求失败 (${response.statusCode}): ${_truncate(errText)}',
          uri: uri,
        );
      }

      final List<int> audioBytes;
      if (config.provider == TtsApiProvider.qwen) {
        final String contentType =
            response.headers.contentType?.mimeType.toLowerCase() ?? '';
        if (contentType.contains('json') ||
            (bodyBytes.isNotEmpty && bodyBytes.first == 0x7B)) {
          final Map<String, dynamic> decoded =
              jsonDecode(utf8.decode(bodyBytes)) as Map<String, dynamic>;
          final String? audioUrl = extractQwenAudioUrl(decoded);
          if (audioUrl == null) {
            final String msg =
                decoded['message'] as String? ?? '响应中未找到 output.audio.url';
            throw FormatException('Qwen-TTS 解析失败: $msg');
          }
          audioBytes = await _downloadAudio(Uri.parse(audioUrl));
        } else {
          audioBytes = bodyBytes;
        }
      } else {
        audioBytes = bodyBytes;
      }

      if (audioBytes.length <= 64) {
        throw const FormatException('在线 TTS 返回音频内容为空');
      }
      return audioBytes;
    } on HttpException catch (_) {
      if (epoch != _cancelEpoch) {
        throw const TtsCancelledException();
      }
      rethrow;
    } on SocketException catch (_) {
      if (epoch != _cancelEpoch) {
        throw const TtsCancelledException();
      }
      rethrow;
    } finally {
      _activeRequests.remove(request);
    }
  }

  /// 粗略但保守地判断 MP3 是否可用作缓存：
  /// - 长度过短（< 1.5KB，约 0.1 秒）直接拒绝；
  /// - 开头必须是合法 MPEG 帧同步字（跳过 ID3v2）；
  /// - 出现重复的 ID3v2 头说明是旧版「流式分块各自编码后拼接」的产物，
  ///   这种文件在块边界会爆音/截断，一律拒绝。
  /// 宁可偶尔多合成一次，也不能把坏文件写进缓存造成永久性吞字。
  static bool _mp3LooksComplete(List<int> bytes) {
    if (bytes.length < 1500) return false;
    int start = 0;
    if (bytes.length > 10 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33) {
      final int size = ((bytes[6] & 0x7f) << 21) |
          ((bytes[7] & 0x7f) << 14) |
          ((bytes[8] & 0x7f) << 7) |
          (bytes[9] & 0x7f);
      start = 10 + size;
    }
    // 前 1KB 内再次出现 "ID3" 视为分块拼接的旧格式。
    int id3Hits = 0;
    final int scanEnd = bytes.length < 1024 ? bytes.length : 1024;
    for (int i = 0; i + 3 <= scanEnd; i++) {
      if (bytes[i] == 0x49 && bytes[i + 1] == 0x44 && bytes[i + 2] == 0x33) {
        id3Hits++;
      }
    }
    if (id3Hits > 1) return false;
    if (start + 4 > bytes.length) return false;
    return bytes[start] == 0xFF && (bytes[start + 1] & 0xE0) == 0xE0;
  }

  static bool _looksLikeWav(List<int> bytes) {
    return bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46;
  }

  Future<List<int>> _downloadAudio(Uri url) async {
    final HttpClientRequest req = await _client.getUrl(url);
    final HttpClientResponse resp = await req.close().timeout(
          const Duration(seconds: 25),
        );
    final List<int> bytes = await _readResponseBytes(resp);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('音频下载失败 (${resp.statusCode})', uri: url);
    }
    return bytes;
  }

  Future<List<int>> _readResponseBytes(HttpClientResponse response) async {
    final List<int> buffer = <int>[];
    await for (final List<int> chunk in response) {
      buffer.addAll(chunk);
    }
    return buffer;
  }

  String _truncate(String text) =>
      text.length > 160 ? '${text.substring(0, 160)}…' : text;

  void dispose() {
    _client.close(force: true);
  }
}
