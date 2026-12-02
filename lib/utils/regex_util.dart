/// 正则常量集中管理，供文本清洗与分句复用。
class RegexUtil {
  RegexUtil._();

  /// HTML 实体（命名）。
  static final RegExp namedEntity = RegExp(r'&[A-Za-z][A-Za-z0-9]{1,20};');

  /// HTML 实体（数字）。
  static final RegExp numericEntity = RegExp(r'&#(x[0-9a-fA-F]+|\d+);');

  /// 脚注标记：[1]、［12］、〔3〕。
  static final RegExp footnote = RegExp(r'[\[［〔]\s*\d{1,3}\s*[\]］〕]');

  /// 单独成行的页码。
  static final RegExp standalonePageNumber = RegExp(
    r'^\s*(?:[-—–]\s*)?(?:第\s*)?\d{1,4}\s*(?:页)?\s*(?:[-—–]\s*)?$',
  );

  /// 句末标点（中文 + 英文）。
  static final RegExp sentenceEnd = RegExp(r'[。！？!?；;…]');

  /// 分句用逗号/破折号类软标点。
  static final RegExp clauseDelimiter = RegExp(r'[，,、：:—]');

  /// 需要移除的 HTML 标签（脚本/样式/导航）。
  static final RegExp noiseTags = RegExp(
      r'<(script|style|head|nav)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false);
}
