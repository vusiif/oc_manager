/// 解析纪元年份的标准化结果 (CONSIST-002)
class ParsedYearResult {
  /// 解析出的实际纪元年份整数（公元前为负数）
  final int? year;

  /// 是否属于模糊/不详/神话时代等不可比较的模糊日期
  final bool isAmbiguous;

  /// 是否为公元前/BCE
  final bool isBce;

  /// 原始字符串
  final String raw;

  /// 可选纪元前缀（如 “第一纪元”、“第二纪元”、“星历”）；通用公元纪年归一化为 null
  final String? era;

  const ParsedYearResult({
    required this.year,
    required this.isAmbiguous,
    required this.isBce,
    required this.raw,
    this.era,
  });

  /// 是否具有可比较的精确数值
  bool get hasExactYear => year != null && !isAmbiguous;

  /// 两个解析结果是否可在同一纪元坐标系下做数值大小比较
  bool isComparableWith(ParsedYearResult other) {
    if (!hasExactYear || !other.hasExactYear) return false;
    if (era != null && other.era != null && era != other.era) {
      return false;
    }
    return true;
  }
}

/// 兼容别名，供调用方按 `ParsedTimelineYear` 引用
typedef ParsedTimelineYear = ParsedYearResult;

/// 纪元时间解析与模糊判定工具 (CONSIST-002)
class TimelineDateParser {
  const TimelineDateParser._();

  /// 常见的模糊/留白词汇
  static const Set<String> _ambiguousKeywords = {
    '未知',
    '不详',
    '不详年代',
    '很久以前',
    '上古',
    '太古',
    '远古',
    '洪荒',
    '神话',
    '神话时代',
    '传说',
    '起源',
    '旧日',
    '古代',
    '???',
    '??',
    '?',
  };

  /// 明确的近似/不确定表达
  static final RegExp _approxRegex = RegExp(
    r'约|大约|左右|前后|大概|circa|ca\.|approx|\?|？',
    caseSensitive: false,
  );

  /// 年份区间表达（如 "1000-1050", "1000~1050", "1000至1050"）
  static final RegExp _rangeRegex = RegExp(r'\d+\s*[-~～—–至到]\s*\d+');

  /// 完整的年-月-日（如 "1024-05-12"），连字符不表示区间
  static final RegExp _isoDateRegex = RegExp(
    r'(?<!\d)(\d+)-(?:0?[1-9]|1[0-2])-(?:0?[1-9]|[12]\d|3[01])(?![\d-])',
  );

  /// 世纪表达（如 "19世纪", "21st century"）
  static final RegExp _centuryRegex = RegExp(
    r'(\d+\s*世纪|\d+(?:st|nd|rd|th)\s*century)',
    caseSensitive: false,
  );

  /// 缺少明确年份的月日表达（如 "3月15日", "12月1日", "3月"）
  static final RegExp _monthDayOnlyRegex = RegExp(
    r'^\D*\d{1,2}\s*月(?:\s*\d{1,2}\s*[日号]?)?$',
  );

  /// 明确的公元前 / BCE 标记（避免误伤 "战前 1024年"、"2024年前后"、"ABC 2024"）
  static final RegExp _explicitBceLeadingQianRegex = RegExp(
    r'(?:^|[\s(（\[【])前\s*\d+\s*年',
  );
  static final RegExp _explicitBceAsciiRegex = RegExp(
    r'(?:^|[^a-zA-Z])b\.?c\.?e?\.?(?:$|[^a-zA-Z])',
    caseSensitive: false,
  );
  static final RegExp _leadingNegativeRegex = RegExp(r'^-\s*\d+');

  /// 显式纪元前缀（含数字的纪元如 "第1纪元"、"Era 2"，或汉字纪元如 "第一纪元"）
  static final RegExp _namedEraRegex = RegExp(
    r'^(第[一二三四五六七八九十百千零〇两\d]+纪元?|Era\s*\d+)\s*',
    caseSensitive: false,
  );

  /// 归一化后视为通用默认纪元（null）的前缀
  static final RegExp _defaultEraTokensRegex = RegExp(
    r'^(?:公元前?|前|a\.?d\.?|c\.?e\.?|b\.?c\.?e?\.?|第|-|\s)+$',
    caseSensitive: false,
  );

  /// 解析纪元年份。若数据模糊或无法判定，保证不武断猜测。
  static ParsedYearResult parseYear(String raw) {
    if (raw.trim().isEmpty) {
      return ParsedYearResult(
        year: null,
        isAmbiguous: true,
        isBce: false,
        raw: raw,
      );
    }

    // 完整日期只取年份；两个日期之间仍会被识别为区间
    final clean = raw.trim().replaceAllMapped(
      _isoDateRegex,
      (m) => m.group(1)!,
    );

    // 1. 检查是否命中模糊/留白前缀或关键词（无需强制 ASCII 空格，例如 "上古3年"）
    for (final kw in _ambiguousKeywords) {
      if (clean == kw ||
          clean.startsWith(kw) ||
          clean.endsWith(kw) ||
          clean.contains('($kw)') ||
          clean.contains('（$kw）')) {
        return ParsedYearResult(
          year: null,
          isAmbiguous: true,
          isBce: false,
          raw: raw,
        );
      }
    }

    // 2. 区间、近似表达、世纪或缺失年份的纯月日，均标记为模糊
    if (_rangeRegex.hasMatch(clean) ||
        _approxRegex.hasMatch(clean) ||
        _centuryRegex.hasMatch(clean) ||
        _monthDayOnlyRegex.hasMatch(clean)) {
      return ParsedYearResult(
        year: null,
        isAmbiguous: true,
        isBce: false,
        raw: raw,
      );
    }

    // 3. 剥离显式纪元前缀（如 "第一纪元 500年"、"第2纪元 100年"、"Era 2 50"）
    String? extractedEra;
    String working = clean;
    final namedEraMatch = _namedEraRegex.firstMatch(clean);
    if (namedEraMatch != null) {
      final candidateRemainder = clean.substring(namedEraMatch.end).trim();
      if (RegExp(r'\d+').hasMatch(candidateRemainder)) {
        extractedEra = namedEraMatch.group(1)!.trim();
        working = candidateRemainder;
      }
    }

    // 4. 严格判定公元前 / BCE / 负年份
    final isBce =
        working.contains('公元前') ||
        _explicitBceLeadingQianRegex.hasMatch(working) ||
        _explicitBceAsciiRegex.hasMatch(working) ||
        _leadingNegativeRegex.hasMatch(working);

    // 5. 提取数字部分
    final digitMatch = RegExp(r'\d+').firstMatch(working);
    if (digitMatch == null) {
      // 纯汉字且未命中数字，安全标记为模糊，不武断断言
      return ParsedYearResult(
        year: null,
        isAmbiguous: true,
        isBce: isBce,
        raw: raw,
        era: extractedEra,
      );
    }

    final intVal = int.tryParse(digitMatch.group(0)!);
    if (intVal == null) {
      return ParsedYearResult(
        year: null,
        isAmbiguous: true,
        isBce: isBce,
        raw: raw,
        era: extractedEra,
      );
    }

    // 若未命中显式 "第X纪元"，尝试从数字前文提取自定义纪元前缀（如 "星历"、"黑暗之门"）
    if (extractedEra == null) {
      final rawPrefix = working.substring(0, digitMatch.start).trim();
      if (rawPrefix.isNotEmpty && !_defaultEraTokensRegex.hasMatch(rawPrefix)) {
        final cleanedPrefix = rawPrefix
            .replaceAll(RegExp(r'[\s\-:：·]+$'), '')
            .trim();
        if (cleanedPrefix.isNotEmpty &&
            !_defaultEraTokensRegex.hasMatch(cleanedPrefix)) {
          extractedEra = cleanedPrefix;
        }
      }
    }

    final resolvedYear = isBce ? -intVal : intVal;

    return ParsedYearResult(
      year: resolvedYear,
      isAmbiguous: false,
      isBce: isBce,
      raw: raw,
      era: extractedEra,
    );
  }
}
