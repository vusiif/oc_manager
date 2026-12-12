import 'package:flutter/material.dart';
import '../../data/database/app_database.dart';

/// 维基式人名双向链接解析工具
class WikiLinkParser {
  /// 匹配 [[角色名]] 的正则表达式（排除换行与反括号）
  static final RegExp wikiLinkRegex = RegExp(r'\[\[([^\]\r\n]+)\]\]');

  /// 从一段文本中提取所有被引用的名字（去重并保留出现次序）
  static List<String> extractTargetNames(String text) {
    if (text.isEmpty || !text.contains('[[')) return const [];
    final matches = wikiLinkRegex.allMatches(text);
    final names = <String>{};
    for (final m in matches) {
      final name = m.group(1)?.trim();
      if (name != null && name.isNotEmpty) {
        names.add(name);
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
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed == cleanTarget || trimmed.toLowerCase() == lowerTarget) {
        return true;
      }
    }
    return false;
  }

  /// 提取包含指定角色名引用的上下文摘要句子（前后截取）
  static List<String> extractContextSnippets(String text, String targetName) {
    if (text.isEmpty || targetName.isEmpty) return const [];
    final cleanTarget = targetName.trim();
    final lines = text.split('\n');
    final snippets = <String>[];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      if (trimmed.contains('[[$cleanTarget]]') ||
          trimmed.contains(cleanTarget)) {
        // 如果该行过长，截取包含关键词的前后 80 个字符
        final idx = trimmed.indexOf(cleanTarget);
        if (trimmed.length > 120 && idx >= 0) {
          final start = (idx - 30).clamp(0, trimmed.length);
          final end = (idx + cleanTarget.length + 50).clamp(0, trimmed.length);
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

  /// 将包含 [[词条名]] 的文本解析为可在 RichText 或 Text.rich 中展示的 InlineSpan 列表（支持角色与世界观百科实体）
  static List<InlineSpan> buildWikiSpans({
    required String text,
    required Map<String, Character> nameToCharacterMap,
    Map<String, LoreEntity>? nameToLoreEntityMap,
    required void Function(Character target) onCharacterTap,
    void Function(LoreEntity target)? onLoreEntityTap,
    required BuildContext context,
    TextStyle? defaultStyle,
  }) {
    if (text.isEmpty) return const [];

    final theme = Theme.of(context);
    final baseStyle =
        defaultStyle ??
        TextStyle(
          fontSize: 14,
          height: 1.6,
          color: theme.colorScheme.onSurface,
        );

    if (!text.contains('[[')) {
      return [TextSpan(text: text, style: baseStyle)];
    }

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in wikiLinkRegex.allMatches(text)) {
      // 1. 匹配前的纯文本
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: text.substring(lastEnd, match.start),
            style: baseStyle,
          ),
        );
      }

      // 2. 双向链接 [[实体名]]
      final rawTargetName = match.group(1)?.trim() ?? '';
      final targetChar = nameToCharacterMap[rawTargetName];
      final targetLore = nameToLoreEntityMap?[rawTargetName];

      if (targetChar != null) {
        // 匹配到有效角色：高保真胶囊式可点击链接
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => onCharacterTap(targetChar),
                child: Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.35),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 13,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        rawTargetName,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (targetLore != null) {
        // 匹配到百科实体：类型特异性主题色胶囊
        final loreColor = _getLoreColor(targetLore.entityType);
        final loreIcon = _getLoreIcon(targetLore.entityType);

        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => onLoreEntityTap?.call(targetLore),
                child: Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: loreColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: loreColor.withValues(alpha: 0.4),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(loreIcon, size: 13, color: loreColor),
                      const SizedBox(width: 3),
                      Text(
                        rawTargetName,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: loreColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        // 未在世界观中匹配到该实体（不存在或拼写错误）：灰底虚线提醒
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Tooltip(
              message: '未在该世界观中找到设定或角色 “$rawTargetName”',
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant,
                    style: BorderStyle.solid,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.help_outline_rounded,
                      size: 12,
                      color: theme.colorScheme.outline,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      rawTargetName,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.outline,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      lastEnd = match.end;
    }

    // 3. 尾部纯文本
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: baseStyle));
    }

    return spans;
  }

  static Color _getLoreColor(String type) {
    switch (type) {
      case 'location':
        return const Color(0xFF10B981);
      case 'faction':
        return const Color(0xFF6366F1);
      case 'race':
        return const Color(0xFFF59E0B);
      case 'item':
        return const Color(0xFFEC4899);
      case 'ability':
        return const Color(0xFF8B5CF6);
      default:
        return const Color(0xFF64748B);
    }
  }

  static IconData _getLoreIcon(String type) {
    switch (type) {
      case 'location':
        return Icons.location_on;
      case 'faction':
        return Icons.shield;
      case 'race':
        return Icons.diversity_3;
      case 'item':
        return Icons.diamond;
      case 'ability':
        return Icons.auto_awesome;
      default:
        return Icons.menu_book;
    }
  }
}
