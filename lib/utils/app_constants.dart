/// 全局常量。
class AppConstants {
  AppConstants._();

  /// 后台预合成窗口：播放第 N 句时，最多提前合成 N+1 ~ N+5。
  static const int ttsPrefetchWindow = 5;

  /// 每播放 N 句才扫一次磁盘清理旧 WAV。
  ///
  /// 逐句全目录扫描会在长章节里累积成大量 IO（200 句 = 200 次遍历），
  /// 因此内存索引逐句清理、磁盘清理降频执行。
  static const int diskCleanupInterval = 8;

  /// 内存中 WAV 路径索引的硬上限（超出时按插入顺序淘汰最旧的）。
  ///
  /// 防止用户长时间跨章乱跳时 Map 无界增长。
  static const int wavCacheMaxEntries = 48;

  /// TTS 缓存根目录名（位于 getTemporaryDirectory 下）。
  static const String ttsCacheDirName = 'tts_cache';

  /// 音频通知渠道。
  static const String audioNotificationChannelId =
      'com.example.epub_listener.channel.audio';
  static const String audioNotificationChannelName = '听书播放';
}
