/// 文本有效性判定工具（纯函数，便于单测）。
///
/// 背景：EPUB 清洗后会残留「……」、『——』、'***'、'　' 这类只含标点/符号/
/// 空白的碎片。若直接喂给 TTS，轻则合成出 0 长度音频，重则让原生推理返回空
/// 采样导致整条连播链路抛异常中断。因此在分句阶段就过滤掉无可读字符的句子。
class TextUtil {
  TextUtil._();

  /// 判断文本是否含有可朗读字符（字母 / 数字 / 汉字 / 假名 / 韩文等）。
  ///
  /// 标点（Po/Pd/Pc）、符号（Sm/So 如 emoji）、空白一律不算可读内容。
  /// 不用 `\p{L}` 正则——Dart 的 Unicode 属性转义支持依赖版本，手写码点区间
  /// 判定跨平台、跨 SDK 版本行为完全一致。
  static bool hasReadableContent(String text) {
    for (final int rune in text.runes) {
      if (_isReadableRune(rune)) return true;
    }
    return false;
  }

  /// 过滤掉无可读字符的句子，保持原有顺序。
  static List<String> filterReadable(Iterable<String> sentences) {
    return sentences
        .where((String sentence) => hasReadableContent(sentence))
        .toList(growable: false);
  }

  static bool _isReadableRune(int c) {
    // 拉丁字母与阿拉伯数字
    if (c >= 0x30 && c <= 0x39) return true; // 0-9
    if (c >= 0x41 && c <= 0x5A) return true; // A-Z
    if (c >= 0x61 && c <= 0x7A) return true; // a-z
    if (c >= 0x00C0 && c <= 0x024F) return true; // 拉丁扩展（带变音符）
    // 希腊 / 西里尔
    if (c >= 0x0370 && c <= 0x04FF) return true;
    // 希伯来 / 阿拉伯
    if (c >= 0x0590 && c <= 0x06FF) return true;
    // 天城文等南亚文字
    if (c >= 0x0900 && c <= 0x0DFF) return true;
    // 日文假名
    if (c >= 0x3040 && c <= 0x30FF) return true;
    // 汉字（扩展 A / 基本区 / 兼容区 / 扩展 B 及以后）
    if (c >= 0x3400 && c <= 0x4DBF) return true;
    if (c >= 0x4E00 && c <= 0x9FFF) return true;
    if (c >= 0xF900 && c <= 0xFAFF) return true;
    if (c >= 0x20000 && c <= 0x2FA1F) return true;
    // 韩文
    if (c >= 0xAC00 && c <= 0xD7AF) return true;
    // 全角数字 / 字母 / 半角片假名
    if (c >= 0xFF10 && c <= 0xFF19) return true;
    if (c >= 0xFF21 && c <= 0xFF3A) return true;
    if (c >= 0xFF41 && c <= 0xFF5A) return true;
    if (c >= 0xFF66 && c <= 0xFF9F) return true;
    return false;
  }
}
