/// 维基式人名双向链接解析工具
class WikiLinkParser {
  /// 匹配 [[角色名]] 或 [[目标|显示名]] 的正则表达式（排除换行与嵌套方括号）
  static final RegExp wikiLinkRegex = RegExp(r'\[\[([^\[\]\r\n]+)\]\]');

  /// 解析双链内部语法：`Target` 或 `Target|Display`
  static ({String target, String display}) parseLinkContent(String raw) {
    final pipeIdx = raw.indexOf('|');
    if (pipeIdx < 0) {
      final trimmed = raw.trim();
      return (target: trimmed, display: trimmed);
    }
    final target = raw.substring(0, pipeIdx).trim();
    final display = raw.substring(pipeIdx + 1).trim();
    return (target: target, display: display.isNotEmpty ? display : target);
  }

  /// 去掉双链的方括号，只留显示名，用于不能点开链接的摘要
  static String plainText(String text) => text.replaceAllMapped(
    wikiLinkRegex,
    (m) => parseLinkContent(m.group(1)!).display,
  );

  /// 从一段文本中提取所有被引用的名字（去重并保留出现次序）
  static List<String> extractTargetNames(String text) {
    if (text.isEmpty || !text.contains('[[')) return const [];
    final matches = wikiLinkRegex.allMatches(text);
    final names = <String>{};
    for (final m in matches) {
      final raw = m.group(1);
      if (raw == null) continue;
      final target = parseLinkContent(raw).target;
      if (target.isNotEmpty) {
        names.add(target);
      }
    }
    return names.toList();
  }

  /// 检查文本是否引用了指定的角色名
  static bool hasReferenceTo(String text, String targetName) {
    if (text.isEmpty || targetName.isEmpty) return false;
    final firstOpen = text.indexOf('[[');
    if (firstOpen < 0) return false;
    if (text.indexOf(']]', firstOpen + 2) < 0) return false;

    final cleanTarget = targetName.trim();
    if (cleanTarget.isEmpty) return false;

    final lowerTarget = cleanTarget.toLowerCase();
    // 对无大小写区分的目标名（如中文/数字），直接做 O(n) 原生子串快速剪枝
    if (lowerTarget == cleanTarget.toUpperCase() &&
        !text.contains(cleanTarget)) {
      return false;
    }

    for (final match in wikiLinkRegex.allMatches(text)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final target = parseLinkContent(raw).target;
      if (target.isEmpty) continue;
      if (target == cleanTarget || target.toLowerCase() == lowerTarget) {
        return true;
      }
    }
    return false;
  }

  /// 提取包含指定角色名双链引用的上下文摘要句子（要求显式 [[...]] 语法匹配，前后截取）
  static List<String> extractContextSnippets(String text, String targetName) {
    if (text.isEmpty || targetName.isEmpty) return const [];
    final cleanTarget = targetName.trim();
    if (cleanTarget.isEmpty) return const [];
    final lowerTarget = cleanTarget.toLowerCase();

    final lines = text.split('\n');
    final snippets = <String>[];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.contains('[[')) continue;

      RegExpMatch? matchedLink;
      for (final m in wikiLinkRegex.allMatches(trimmed)) {
        final raw = m.group(1);
        if (raw == null) continue;
        final target = parseLinkContent(raw).target;
        if (target.isNotEmpty &&
            (target == cleanTarget || target.toLowerCase() == lowerTarget)) {
          matchedLink = m;
          break;
        }
      }

      if (matchedLink != null) {
        // 如果该行过长，截取包含匹配双链的前后上下文
        if (trimmed.length > 120) {
          final start = (matchedLink.start - 30).clamp(0, trimmed.length);
          final end = (matchedLink.end + 50).clamp(0, trimmed.length);
          final sub = trimmed.substring(start, end);
          final prefix = start > 0 ? '…' : '';
          final suffix = end < trimmed.length ? '…' : '';
          snippets.add('$prefix$sub$suffix');
        } else {
          snippets.add(trimmed);
        }
      }
    }

    return snippets;
  }
}
