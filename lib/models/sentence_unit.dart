import '../utils/formula_speech_converter.dart';

/// 句子双轨模型：显示文本与朗读文本彻底解耦。
///
/// - [displayText]：保留原始排版与 LaTeX 公式定界符，专供 UI 渲染。
/// - [spokenText]：经 [FormulaSpeechConverter] 转换后的纯自然语言，专供 TTS 与缓存键计算。
///   若原句不含公式，[spokenText] 与 [displayText] 完全一致。
class SentenceUnit {
  const SentenceUnit({
    required this.displayText,
    required this.spokenText,
  });

  factory SentenceUnit.fromText(String text) {
    return SentenceUnit(
      displayText: text,
      spokenText: FormulaSpeechConverter.toSpokenText(text),
    );
  }

  static List<SentenceUnit> fromList(List<String> texts) =>
      texts.map(SentenceUnit.fromText).toList(growable: false);

  final String displayText;
  final String spokenText;
}
