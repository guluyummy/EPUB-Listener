// ignore_for_file: experimental_member_use

import 'package:just_audio/just_audio.dart';

/// 在线 TTS 的流式音频源。
///
/// 服务端会边合成边返回 MP3 分块；just_audio 通过本地代理读取该流，
/// 因此可以在整段合成完成前开始播放。
class OnlineStreamAudioSource extends StreamAudioSource {
  OnlineStreamAudioSource({required this.openStream});

  final Future<Stream<List<int>>> Function() openStream;
  bool _requested = false;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    if (_requested || start != null || end != null) {
      throw StateError('在线 TTS 流式音频不支持 Range 重放');
    }
    _requested = true;
    final Stream<List<int>> stream = await openStream();
    return StreamAudioResponse(
      rangeRequestsSupported: false,
      sourceLength: null,
      contentLength: null,
      offset: null,
      stream: stream,
      contentType: 'audio/mpeg',
    );
  }
}
