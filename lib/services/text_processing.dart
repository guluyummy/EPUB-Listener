import '../utils/regex_util.dart';
import '../utils/text_util.dart';

/// 文本清洗器：去 HTML 实体、脚注、页码、多余空白。
class TextCleaner {
  TextCleaner._();

  static const Map<String, String> _entities = <String, String>{
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
    '&hellip;': '…',
    '&mdash;': '—',
    '&ndash;': '–',
    '&ldquo;': '“',
    '&rdquo;': '”',
    '&lsquo;': '‘',
    '&rsquo;': '’',
  };

  // Dart RegExp 不支持 \u{XXXX} 花括号写法，必须用 4 位 \uXXXX
  static final RegExp _whitespace = RegExp(r'[\s\u00A0\u3000\u200B\uFEFF]+');
  static final RegExp _formulaSpan = RegExp(
    r'\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\$[^\$]+?\$|\\\([\s\S]+?\\\)',
  );

  static String clean(String raw) {
    if (raw.isEmpty) return '';
    String text = raw;

    entitiesLoop:
    while (true) {
      for (final MapEntry<String, String> entry in _entities.entries) {
        if (text.contains(entry.key)) {
          text = text.replaceAll(entry.key, entry.value);
          continue entitiesLoop;
        }
      }
      break;
    }

    text = text.replaceAllMapped(RegexUtil.numericEntity, (Match match) {
      final String code = match.group(1)!;
      final int? cp = code.startsWith('x')
          ? int.tryParse(code.substring(1), radix: 16)
          : int.tryParse(code);
      if (cp == null || cp < 0 || cp > 0x10FFFF) return '';
      if (cp < 0x20 && cp != 0x0A) return '';
      return String.fromCharCode(cp);
    });

    // 保护公式片段，防止脚注正则（误删 \sqrt[3]{x}）与 HTML 标签正则（误删 $a < b > c$）破坏 LaTeX。
    final List<String> protectedFormulas = <String>[];
    if (text.contains(r'$') || text.contains(r'\')) {
      text = text.replaceAllMapped(_formulaSpan, (Match m) {
        final int idx = protectedFormulas.length;
        // 块级公式内部换行折叠为空格，避免按行切分时把 $$...$$ 劈成两半。
        protectedFormulas.add(m.group(0)!.replaceAll(RegExp(r'\s+'), ' '));
        return '\uE000MATH$idx\uE001';
      });
    }

    text = text.replaceAll(RegexUtil.footnote, '');
    text = text.replaceAll(
      RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false),
      '\n',
    );
    text = text.replaceAll(RegExp(r'<[^>]{1,200}>'), '');

    if (protectedFormulas.isNotEmpty) {
      for (int i = 0; i < protectedFormulas.length; i++) {
        text = text.replaceAll('\uE000MATH$i\uE001', protectedFormulas[i]);
      }
    }

    final List<String> keptLines = <String>[];
    for (final String line in text.split('\n')) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (RegexUtil.standalonePageNumber.hasMatch(trimmed)) continue;
      keptLines.add(trimmed);
    }

    return keptLines
        .map((String line) => line.replaceAll(_whitespace, ' ').trim())
        .where((String line) => line.isNotEmpty)
        .join('\n')
        .trim();
  }
}

/// 智能分句器：短句合并，超过 45 字按中点软标点拆分为 25~45 字片段，无软标点超 60 字硬切。
class SentenceSplitter {
  const SentenceSplitter({
    this.minLength = defaultMinLength,
    this.softSplitLength = defaultSoftSplitLength,
    this.maxLength = defaultMaxLength,
  });

  static const int defaultMinLength = 25;
  static const int defaultSoftSplitLength = 45;
  static const int defaultMaxLength = 60;

  final int minLength;
  final int softSplitLength;
  final int maxLength;

  List<String> split(String chapterText) {
    if (chapterText.trim().isEmpty) return const <String>[];

    final List<String> raw = _splitByEndPunctuation(chapterText);
    final List<String> merged = _mergeShortSentences(raw);
    final List<String> result = <String>[];
    final int splitTrigger =
        softSplitLength < maxLength ? softSplitLength : maxLength;

    for (final String sentence in merged) {
      if (_length(sentence) <= splitTrigger) {
        result.add(sentence);
      } else {
        result.addAll(_splitLongSentence(sentence));
      }
    }
    // 过滤纯标点/符号/空白碎片（如「……」「——」「***」）：
    // 这类句子交给 TTS 只会得到空音频，进而打断整章连播。
    return TextUtil.filterReadable(
      result.where((String s) => s.trim().isNotEmpty),
    );
  }

  static const String _closingPuncts = '”’」』）)】]》>"\'';

  List<String> _splitByEndPunctuation(String text) {
    final List<String> result = <String>[];
    final StringBuffer buffer = StringBuffer();
    final List<int> runes = text.runes.toList(growable: false);
    String? mathClose;

    for (int i = 0; i < runes.length; i++) {
      final String char = String.fromCharCode(runes[i]);
      final String? nextChar =
          i + 1 < runes.length ? String.fromCharCode(runes[i + 1]) : null;

      if (mathClose != null) {
        buffer.write(char);
        if (mathClose.length == 2) {
          if (char == mathClose[0] && nextChar == mathClose[1]) {
            buffer.write(nextChar);
            i++;
            mathClose = null;
          }
        } else if (char == mathClose) {
          mathClose = null;
        }
        continue;
      }

      if (char == '\$') {
        buffer.write(char);
        if (nextChar == '\$') {
          buffer.write(nextChar);
          i++;
          mathClose = '\$\$';
        } else {
          mathClose = '\$';
        }
        continue;
      }
      if (char == '\\' && (nextChar == '(' || nextChar == '[')) {
        buffer
          ..write(char)
          ..write(nextChar);
        i++;
        mathClose = nextChar == '(' ? r'\)' : r'\]';
        continue;
      }

      buffer.write(char);

      if (char == '\n') {
        final String pending = buffer.toString().trim();
        if (pending.isNotEmpty) result.add(pending);
        buffer.clear();
      } else if (RegexUtil.sentenceEnd.hasMatch(char)) {
        // 连续句末标点（如「……」「？！」「！！！」）与紧随其后的右引号/右括号
        // 必须归入同一句，避免把「”」或第二个「…」甩到下一句开头导致断句错乱。
        while (i + 1 < runes.length) {
          final String next = String.fromCharCode(runes[i + 1]);
          if (RegexUtil.sentenceEnd.hasMatch(next) ||
              _closingPuncts.contains(next)) {
            buffer.write(next);
            i++;
          } else {
            break;
          }
        }
        result.add(buffer.toString().trim());
        buffer.clear();
      }
    }

    final String tail = buffer.toString().trim();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }

  static bool _endsWithSentencePunct(String text) {
    final String trimmed = text.trimRight();
    if (trimmed.isEmpty) return false;
    final List<int> runes = trimmed.runes.toList(growable: false);
    int idx = runes.length - 1;
    while (
        idx >= 0 && _closingPuncts.contains(String.fromCharCode(runes[idx]))) {
      idx--;
    }
    if (idx < 0) return false;
    return RegexUtil.sentenceEnd.hasMatch(String.fromCharCode(runes[idx]));
  }

  List<String> _mergeShortSentences(List<String> sentences) {
    if (sentences.isEmpty) return const <String>[];

    final List<String> result = <String>[];
    final StringBuffer buffer = StringBuffer();

    for (int i = 0; i < sentences.length; i++) {
      final String sentence = sentences[i];
      final bool isLast = i == sentences.length - 1;
      final String currentBuf = buffer.toString().trim();
      final int bufferedLength = _length(currentBuf);
      final int candidateLength = bufferedLength + _length(sentence);

      // 无句末标点的短行（如章节标题/小节标题）不与下一句硬拼，避免读成连词无停顿。
      if (bufferedLength > 0 && !_endsWithSentencePunct(currentBuf)) {
        result.add(currentBuf);
        buffer.clear();
      } else if (bufferedLength >= minLength && candidateLength > maxLength) {
        result.add(currentBuf);
        buffer.clear();
      }
      buffer.write(sentence);

      final String updatedBuf = buffer.toString().trim();
      if (_length(updatedBuf) >= minLength ||
          !_endsWithSentencePunct(updatedBuf) ||
          isLast) {
        result.add(updatedBuf);
        buffer.clear();
      }
    }

    final String tail = buffer.toString().trim();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }

  List<String> _splitLongSentence(String sentence) {
    final int totalLen = _length(sentence);
    final int trigger =
        softSplitLength < maxLength ? softSplitLength : maxLength;
    if (totalLen <= trigger) return <String>[sentence];

    final List<String> clauses = _splitKeepingDelimiter(sentence);
    if (clauses.length <= 1) {
      return totalLen > maxLength ? _hardSplit(sentence) : <String>[sentence];
    }

    // 在最接近句中位置的软标点（，、：,）处对半拆分，避免贪心拼出过长片段。
    final double targetMid = totalLen / 2.0;
    int bestSplitIdx = -1;
    double bestDist = double.infinity;
    int prefixLen = 0;
    for (int i = 0; i < clauses.length - 1; i++) {
      prefixLen += _length(clauses[i]);
      final int rightLen = totalLen - prefixLen;
      if (prefixLen == 0 || rightLen == 0) continue;
      final double dist = (prefixLen - targetMid).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestSplitIdx = i;
      }
    }

    if (bestSplitIdx >= 0) {
      final String left = clauses.sublist(0, bestSplitIdx + 1).join().trim();
      final String right = clauses.sublist(bestSplitIdx + 1).join().trim();
      final int leftLen = _length(left);
      final int rightLen = _length(right);
      // 只有当左右两侧都不会变成极短碎片时才在软标点处对半切分。
      if (leftLen >= 10 && rightLen >= 10) {
        return <String>[
          ..._splitLongSentence(left),
          ..._splitLongSentence(right),
        ];
      }
    }

    // 软标点太靠边导致无法均衡拆分：若超过硬上限则按 maxLength 强制切分。
    return totalLen > maxLength ? _hardSplit(sentence) : <String>[sentence];
  }

  List<String> _splitKeepingDelimiter(String text) {
    final List<String> result = <String>[];
    final StringBuffer buffer = StringBuffer();
    final List<int> runes = text.runes.toList(growable: false);
    String? mathClose;
    for (int i = 0; i < runes.length; i++) {
      final String char = String.fromCharCode(runes[i]);
      final String? nextChar =
          i + 1 < runes.length ? String.fromCharCode(runes[i + 1]) : null;
      if (mathClose != null) {
        buffer.write(char);
        if (mathClose.length == 2) {
          if (char == mathClose[0] && nextChar == mathClose[1]) {
            buffer.write(nextChar);
            i++;
            mathClose = null;
          }
        } else if (char == mathClose) {
          mathClose = null;
        }
        continue;
      }
      if (char == '\$') {
        buffer.write(char);
        if (nextChar == '\$') {
          buffer.write(nextChar);
          i++;
          mathClose = '\$\$';
        } else {
          mathClose = '\$';
        }
        continue;
      }
      if (char == '\\' && (nextChar == '(' || nextChar == '[')) {
        buffer
          ..write(char)
          ..write(nextChar);
        i++;
        mathClose = nextChar == '(' ? r'\)' : r'\]';
        continue;
      }
      buffer.write(char);
      if (char == '—') {
        final bool nextIsDash = nextChar == '—';
        if (!nextIsDash) {
          result.add(buffer.toString());
          buffer.clear();
        }
      } else if (RegexUtil.clauseDelimiter.hasMatch(char)) {
        result.add(buffer.toString());
        buffer.clear();
      }
    }
    final String tail = buffer.toString();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }

  List<String> _hardSplit(String text) {
    // 若包含公式片段，切分时保持公式定界符完整，避免把 $$...$$ / $...$ 拦腰截断。
    if (text.contains(r'$') || text.contains(r'\(') || text.contains(r'\[')) {
      final List<String> tokens = _tokenizePreservingFormulas(text);
      final List<String> result = <String>[];
      final StringBuffer buf = StringBuffer();
      int len = 0;
      for (final String token in tokens) {
        final int tLen = _length(token);
        if (len > 0 && len + tLen > maxLength) {
          result.add(buf.toString());
          buf.clear();
          len = 0;
        }
        buf.write(token);
        len += tLen;
      }
      if (len > 0) result.add(buf.toString());
      return result;
    }
    final List<String> chars = text.runes
        .map((int rune) => String.fromCharCode(rune))
        .toList(growable: false);
    final List<String> result = <String>[];
    for (int start = 0; start < chars.length; start += maxLength) {
      final int end = (start + maxLength).clamp(0, chars.length);
      result.add(chars.sublist(start, end).join());
    }
    return result;
  }

  List<String> _tokenizePreservingFormulas(String text) {
    final List<String> tokens = <String>[];
    int cursor = 0;
    for (final RegExpMatch m in TextCleaner._formulaSpan.allMatches(text)) {
      if (m.start > cursor) {
        for (final int rune in text.substring(cursor, m.start).runes) {
          tokens.add(String.fromCharCode(rune));
        }
      }
      tokens.add(m.group(0)!);
      cursor = m.end;
    }
    if (cursor < text.length) {
      for (final int rune in text.substring(cursor).runes) {
        tokens.add(String.fromCharCode(rune));
      }
    }
    return tokens;
  }

  int _length(String text) => text.runes.length;
}
