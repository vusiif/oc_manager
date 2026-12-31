import 'package:oc_manager/core/util/wiki_link_parser.dart';
import '../consistency_models.dart';
import '../consistency_rule.dart';

/// 3. 维基双链有效性与断链检查规则 (RULE_WIKI_LINK_INTEGRITY · CONSIST-003)
class WikiLinkIntegrityRule extends ConsistencyRule {
  @override
  String get ruleId => 'RULE_WIKI_LINK_INTEGRITY';

  @override
  String get name => '维基双链有效性、断链与跨世界观引用检查';

  @override
  String get description =>
      '检查人物小传或百科正文中 [[名称]] 链接是否指向不存在的人物或词条，或跨世界观引用了其他世界观的内容。';

  @override
  IssueCategory get category => IssueCategory.link;

  @override
  IssueSeverity get defaultSeverity => IssueSeverity.error;

  @override
  Future<List<ConsistencyIssue>> evaluate(ConsistencyContext context) async {
    final issues = <ConsistencyIssue>[];
    final charNames = {for (final c in context.characters) c.name.trim()};
    final loreNames = {for (final l in context.lores) l.name.trim()};
    final otherWorldNames = context.otherWorldEntityNames;

    final targetCharId = context.targetCharacterId;
    final targetCharacters = targetCharId != null
        ? context.characters.where((c) => c.id == targetCharId).toList()
        : context.characters;

    // 检查角色描述中的双链
    for (final char in targetCharacters) {
      if (char.description.isEmpty) continue;
      final targetNames = WikiLinkParser.extractTargetNames(char.description);
      for (final targetName in targetNames) {
        if (!charNames.contains(targetName) &&
            !loreNames.contains(targetName)) {
          // 区分：跨世界观引用 vs 彻底失效 (CONSIST-003)
          final isCrossWorld = otherWorldNames.contains(targetName);

          if (isCrossWorld) {
            issues.add(
              ConsistencyIssue(
                id: 'link_cross_world_char_${char.id}_$targetName',
                ruleId: ruleId,
                category: category,
                severity: IssueSeverity.warning,
                title: '检测到跨世界观双链越界引用',
                description:
                    '角色 “${char.name}” 的小传中引用的 “$targetName” 属于其他世界观，无法在当前世界观内直接打开。',
                suggestion:
                    '系统遵循世界观独立隔离原则，双链无法跨世界观穿透。建议在当前世界观建立对应人物或词条，或调整小传文本。',
                evidence: '引用的 “$targetName” 存在于外部世界观中',
                targetType: 'character',
                targetId: char.id,
                targetName: char.name,
              ),
            );
          } else {
            issues.add(
              ConsistencyIssue(
                id: 'link_broken_char_${char.id}_$targetName',
                ruleId: ruleId,
                category: category,
                severity: IssueSeverity.error,
                title: '双向链接失效（目标不存在）',
                description:
                    '角色 “${char.name}” 的小传中引用了不存在的人物或词条 “$targetName”。',
                suggestion: '检查被链接人物或词条名称拼写是否准确，或为 “$targetName” 创建对应人物或词条。',
                evidence: '未命中双链语法: [[$targetName]]',
                targetType: 'character',
                targetId: char.id,
                targetName: char.name,
              ),
            );
          }
        }
      }
    }

    // 若非单人物模式，则检查全部百科词条正文
    if (!context.isSingleCharacterMode) {
      for (final lore in context.lores) {
        if (lore.content.isEmpty) continue;
        final targetNames = WikiLinkParser.extractTargetNames(lore.content);
        for (final targetName in targetNames) {
          if (!charNames.contains(targetName) &&
              !loreNames.contains(targetName)) {
            final isCrossWorld = otherWorldNames.contains(targetName);

            if (isCrossWorld) {
              issues.add(
                ConsistencyIssue(
                  id: 'link_cross_world_lore_${lore.id}_$targetName',
                  ruleId: ruleId,
                  category: category,
                  severity: IssueSeverity.warning,
                  title: '检测到跨世界观双链越界引用',
                  description:
                      '百科词条 “${lore.name}” 的正文中引用的 “$targetName” 属于其他世界观，无法在当前世界观内直接打开。',
                  suggestion:
                      '系统遵循世界观独立隔离原则，双链无法跨世界观穿透。建议在当前世界观建立对应人物或词条，或调整词条文本。',
                  evidence: '引用的 “$targetName” 存在于外部世界观中',
                  targetType: 'lore',
                  targetId: lore.id,
                  targetName: lore.name,
                ),
              );
            } else {
              issues.add(
                ConsistencyIssue(
                  id: 'link_broken_lore_${lore.id}_$targetName',
                  ruleId: ruleId,
                  category: category,
                  severity: IssueSeverity.error,
                  title: '双向链接失效（目标不存在）',
                  description:
                      '百科词条 “${lore.name}” 的正文中引用了不存在的人物或词条 “$targetName”。',
                  suggestion: '修改词条正文里的链接名字，或新建对应的词条或人物。',
                  evidence: '未命中双链语法: [[$targetName]]',
                  targetType: 'lore',
                  targetId: lore.id,
                  targetName: lore.name,
                ),
              );
            }
          }
        }
      }
    }

    return issues;
  }
}
