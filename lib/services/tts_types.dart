import 'dart:isolate';
import 'dart:typed_data';

import '../utils/wav_util.dart';

/// 合成请求（可跨 Isolate 传递）。
class TtsRequest {
  const TtsRequest({
    required this.text,
    required this.speakerId,
    required this.speed,
    this.denoiseLevel = AudioDenoiseLevel.light,
    this.engineType = 'kokoro',
  });

  final String text;
  final int speakerId;
  final double speed;
  final AudioDenoiseLevel denoiseLevel;
  final String engineType;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'text': text,
        'speakerId': speakerId,
        'speed': speed,
        'denoiseLevel': denoiseLevel.index,
        'engineType': engineType,
      };

  factory TtsRequest.fromMap(Map<String, dynamic> map) {
    final int idx =
        map['denoiseLevel'] as int? ?? AudioDenoiseLevel.light.index;
    final AudioDenoiseLevel level =
        (idx >= 0 && idx < AudioDenoiseLevel.values.length)
            ? AudioDenoiseLevel.values[idx]
            : AudioDenoiseLevel.light;
    return TtsRequest(
      text: map['text'] as String? ?? '',
      speakerId: map['speakerId'] as int? ?? 0,
      speed: (map['speed'] as num?)?.toDouble() ?? 1.0,
      denoiseLevel: level,
      engineType: map['engineType'] as String? ?? 'kokoro',
    );
  }
}

/// 合成结果（在 Isolate 内直接编码为 WAV 字节，通过 TransferableTypedData 零拷贝回传）。
class TtsResult {
  const TtsResult({
    required this.text,
    required this.wavBytes,
    required this.sampleRate,
    required this.durationMs,
  });

  final String text;
  final Uint8List wavBytes;
  final int sampleRate;
  final int durationMs;

  bool get isEmpty => wavBytes.length <= 44;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'text': text,
        'wavBytes': TransferableTypedData.fromList(<Uint8List>[wavBytes]),
        'sampleRate': sampleRate,
        'durationMs': durationMs,
      };

  factory TtsResult.fromMap(Map<String, dynamic> map) {
    final Object? raw = map['wavBytes'];
    final Uint8List bytes;
    if (raw is TransferableTypedData) {
      bytes = raw.materialize().asUint8List();
    } else if (raw is Uint8List) {
      bytes = raw;
    } else {
      bytes = Uint8List(0);
    }
    return TtsResult(
      text: map['text'] as String? ?? '',
      wavBytes: bytes,
      sampleRate: map['sampleRate'] as int? ?? 0,
      durationMs: map['durationMs'] as int? ?? 0,
    );
  }
}

/// 模型文件缺失异常。
class MissingModelFilesException implements Exception {
  const MissingModelFilesException(this.missing);

  final List<String> missing;

  @override
  String toString() => '模型文件缺失: ${missing.join(", ")}';
}

/// 合成任务被抢占取消（排队中尚未执行即作废，不是错误）。
class TtsCancelledException implements Exception {
  const TtsCancelledException();

  @override
  String toString() => 'TTS 合成已取消（任务被抢占）';
}

/// iOS App 切换到后台时暂停 Metal GPU 合成（等待回到前台自动恢复，不是错误）。
class TtsBackgroundPausedException implements Exception {
  const TtsBackgroundPausedException();

  @override
  String toString() => 'App 已切入后台，Metal GPU 合成已安全挂起';
}

/// 单句合成返回空音频（0 采样或采样率非法）。
class TtsEmptyAudioException implements Exception {
  const TtsEmptyAudioException(this.text);

  final String text;

  @override
  String toString() =>
      'TTS 合成返回空音频: ${text.length > 20 ? '${text.substring(0, 20)}…' : text}';
}
