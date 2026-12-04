/// 将包含 LaTeX 公式的展示文本转换为适合中文 TTS 朗读的自然文本。
///
/// 纯 Dart 实现，零外部依赖。若输入不含公式定界符，直接原样返回，
/// 保证普通纯文本句子的 `spokenText == displayText`，既有缓存零失效。
class FormulaSpeechConverter {
  FormulaSpeechConverter._();

  static final RegExp _formulaPattern = RegExp(
    r'\$\$([\s\S]+?)\$\$|\$([^\$]+?)\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)',
  );

  static bool hasFormula(String text) => _formulaPattern.hasMatch(text);

  /// 将 [displayText] 中的 LaTeX 公式片段转为自然中文朗读文本。
  static String toSpokenText(String displayText) {
    if (!hasFormula(displayText)) return displayText;

    final String converted = displayText.replaceAllMapped(
      _formulaPattern,
      (Match m) {
        final String tex =
            m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4) ?? '';
        return convertTex(tex);
      },
    );
    return converted.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// 将单段 LaTeX 表达式转为中文自然朗读文本。
  static String convertTex(String tex) {
    String s = tex.trim();
    if (s.isEmpty) return '';

    // 1. 优先展开带花括号的结构：\frac / \dfrac / \tfrac、\sqrt、\text 等。
    s = _replaceFractions(s);
    s = _replaceRoots(s);
    s = _unwrapCommandArgs(s, const <String>[
      'text',
      'mathrm',
      'mathbf',
      'mathit',
      'operatorname',
      'textbf',
      'textit',
    ]);

    // 2. 常见上下标幂次：^2 / ^{2} / ^3 / ^{3} / ^{n} / ^n。
    s = s.replaceAll(RegExp(r'\^\s*\{?\s*2\s*\}?(?![0-9])'), '的平方');
    s = s.replaceAll(RegExp(r'\^\s*\{?\s*3\s*\}?(?![0-9])'), '的立方');
    s = s.replaceAllMapped(
      RegExp(r'\^\s*\{([^{}]+)\}'),
      (Match m) => '的${m.group(1)!.trim()}次方',
    );
    s = s.replaceAllMapped(
      RegExp(r'\^\s*([A-Za-z0-9]+)'),
      (Match m) => '的${m.group(1)}次方',
    );
    s = s.replaceAllMapped(
      RegExp(r'_\s*\{([^{}]+)\}'),
      (Match m) => m.group(1)!.trim(),
    );
    s = s.replaceAll('_', '');

    // 3. 百分数：50% 或 50\% -> 百分之50。
    s = s.replaceAllMapped(
      RegExp(r'(\d+(?:\.\d+)?)\s*\\?%'),
      (Match m) => '百分之${m.group(1)}',
    );
    s = s.replaceAll(r'\%', '百分之').replaceAll('%', '百分之');

    // 4. 常见运算符与数学符号映射。
    const Map<String, String> symbolMap = <String, String>{
      r'\times': '乘以',
      r'\cdot': '乘以',
      r'\div': '除以',
      r'\pm': '正负',
      r'\mp': '负正',
      r'\neq': '不等于',
      r'\ne': '不等于',
      r'\approx': '约等于',
      r'\leq': '小于等于',
      r'\le': '小于等于',
      r'\geq': '大于等于',
      r'\ge': '大于等于',
      r'\sum': '求和',
      r'\prod': '连乘',
      r'\int': '积分',
      r'\infty': '无穷大',
      r'\pi': '派',
      r'\alpha': '阿尔法',
      r'\beta': '贝塔',
      r'\gamma': '伽马',
      r'\delta': '德尔塔',
      r'\theta': '西塔',
      r'\lambda': '拉姆达',
      r'\sigma': '西格玛',
      r'\omega': '欧米伽',
      r'\rightarrow': '趋向于',
      r'\to': '趋向于',
      r'\in': '属于',
      r'\subset': '包含于',
      r'\cup': '并',
      r'\cap': '交',
    };
    // 按命令长度降序替换，避免 \le 抢先匹配 \leq。
    final List<String> sortedKeys = symbolMap.keys.toList()
      ..sort((String a, String b) => b.length.compareTo(a.length));
    for (final String key in sortedKeys) {
      s = s.replaceAll(key, symbolMap[key]!);
    }

    s = s
        .replaceAll('=', '等于')
        .replaceAll('+', '加')
        .replaceAll('×', '乘以')
        .replaceAll('÷', '除以')
        .replaceAll('≤', '小于等于')
        .replaceAll('≥', '大于等于')
        .replaceAll('≠', '不等于')
        .replaceAll('≈', '约等于')
        .replaceAll('<', '小于')
        .replaceAll('>', '大于');

    // 5. 兜底清洗：去掉残留反斜杠命令前缀与花括号。
    s = s.replaceAll(RegExp(r'\\[A-Za-z]+'), '');
    s = s.replaceAll(RegExp(r'[\\{}]'), '');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _replaceFractions(String input) {
    String s = input;
    final RegExp fracHead = RegExp(r'\\(?:d|t)?frac\b');
    int guard = 0;
    while (guard++ < 20) {
      final Match? match = fracHead.firstMatch(s);
      if (match == null) break;
      final ({String content, int end})? numArg = _readBracedArg(s, match.end);
      if (numArg == null) break;
      final ({String content, int end})? denArg = _readBracedArg(s, numArg.end);
      if (denArg == null) break;
      final String spoken =
          '${convertTex(denArg.content)}分之${convertTex(numArg.content)}';
      s = s.replaceRange(match.start, denArg.end, spoken);
    }
    return s;
  }

  static String _replaceRoots(String input) {
    String s = input;
    final RegExp sqrtHead = RegExp(r'\\sqrt\b');
    int guard = 0;
    while (guard++ < 20) {
      final Match? match = sqrtHead.firstMatch(s);
      if (match == null) break;
      int pos = match.end;
      while (pos < s.length && s[pos] == ' ') {
        pos++;
      }
      String degree = '';
      if (pos < s.length && s[pos] == '[') {
        final int close = s.indexOf(']', pos + 1);
        if (close > pos) {
          degree = s.substring(pos + 1, close).trim();
          pos = close + 1;
        }
      }
      final ({String content, int end})? arg = _readBracedArg(s, pos);
      if (arg == null) break;
      final String inner = convertTex(arg.content);
      final String spoken = degree.isEmpty ? '根号$inner' : '$degree次根号$inner';
      s = s.replaceRange(match.start, arg.end, spoken);
    }
    return s;
  }

  static String _unwrapCommandArgs(String input, List<String> commands) {
    String s = input;
    for (final String cmd in commands) {
      final RegExp head = RegExp('\\\\$cmd\\b');
      int guard = 0;
      while (guard++ < 20) {
        final Match? match = head.firstMatch(s);
        if (match == null) break;
        final ({String content, int end})? arg = _readBracedArg(s, match.end);
        if (arg == null) break;
        s = s.replaceRange(match.start, arg.end, arg.content);
      }
    }
    return s;
  }

  static ({String content, int end})? _readBracedArg(String s, int start) {
    int i = start;
    while (i < s.length && s[i] == ' ') {
      i++;
    }
    if (i >= s.length || s[i] != '{') return null;
    int depth = 0;
    final int contentStart = i + 1;
    for (; i < s.length; i++) {
      if (s[i] == '{') {
        depth++;
      } else if (s[i] == '}') {
        depth--;
        if (depth == 0) {
          return (content: s.substring(contentStart, i), end: i + 1);
        }
      }
    }
    return null;
  }
}
