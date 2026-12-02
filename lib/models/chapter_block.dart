/// 章节内的排版块（段落 / 标题 / 独立公式块）。
///
/// [sentences] 是朗读层的原子单位，顺序与全章句子索引严格一致；
/// [displayText] 只用于渲染层，保留 LaTeX 定界符，可交给公式渲染器。
class ChapterBlock {
  ChapterBlock({required List<String> sentences})
      : sentences = List<String>.unmodifiable(sentences);

  final List<String> sentences;

  String get displayText => sentences.join();

  bool get isEmpty => sentences.isEmpty;
}
