import 'package:oc_manager/data/database/app_database.dart';
import '../consistency_models.dart';
import '../consistency_rule.dart';
import '../timeline_date_parser.dart';

/// 1. 时间轴与生卒年生死区规则 (RULE_TIMELINE_LIFESPAN · CONSIST-002)
class TimelineLifespanRule extends ConsistencyRule {
  @override
  String get ruleId => 'RULE_TIMELINE_LIFESPAN';

  @override
  String get name => '时间轴与生卒年生死区检查';

  @override
  String get description =>
      '诊断生卒年份时序颠倒、生平事件超出生死区间、存活状态与死亡事件冲突，以及凡人极端寿命提示。数据不足或模糊时不武断判断。';

  @override
  IssueCategory get category => IssueCategory.timeline;

  @override
  IssueSeverity get defaultSeverity => IssueSeverity.error;

  /// 精确复合长生/非凡人设定关键词，避免单字 '神'/'魔'/'龙'/'时间' 误伤凡人描述
  static const List<String> _immortalKeywords = [
    '神明',
    '神族',
    '神祇',
    '神灵',
    '半神',
    '天神',
    '古神',
    '仙人',
    '修仙',
    '仙族',
    '神仙',
    '魔族',
    '魔神',
    '恶魔',
    '魔王',
    '龙族',
    '巨龙',
    '古龙',
    '精灵',
    '长生',
    '不朽',
    '不死',
    '永恒',
    '永生',
    '吸血鬼',
    '机械',
    '仿生',
    '人工智能',
    '转世',
    '重生',
    '穿越者',
    '时空旅者',
  ];

  static final RegExp _aiTokenRegex = RegExp(r'\bai\b');

  @override
  Future<List<ConsistencyIssue>> evaluate(ConsistencyContext context) async {
    final issues = <ConsistencyIssue>[];
    final targetCharId = context.targetCharacterId;

    final targetCharacters = targetCharId != null
        ? context.characters.where((c) => c.id == targetCharId).toList()
        : context.characters;

    for (final char in targetCharacters) {
      final charEvents = context.events
          .where((e) => e.characterId == char.id)
          .toList();
      if (charEvents.isEmpty) continue;

      ParsedYearResult? birthParsed;
      ParsedYearResult? deathParsed;
      TimelineEvent? deathEvent;
      final parsedEvents = <(TimelineEvent, ParsedYearResult)>[];

      for (final ev in charEvents) {
        final parsed = TimelineDateParser.parseYear(ev.year);
        // 数据不足、日期模糊时不武断判断 (CONSIST-002)
        if (!parsed.hasExactYear) continue;
        parsedEvents.add((ev, parsed));

        final evYear = parsed.year!;

        final isBirth =
            ev.category == 'birth' ||
            ev.title.contains('出生') ||
            ev.title.contains('诞生') ||
            ev.title.contains('降生');
        final isDeath =
            ev.category == 'death' ||
            ev.title.contains('逝世') ||
            ev.title.contains('阵亡') ||
            ev.title.contains('牺牲') ||
            ev.title.contains('陨落') ||
            ev.title.contains('死亡');

        if (isBirth &&
            (birthParsed == null ||
                (parsed.isComparableWith(birthParsed) &&
                    evYear < birthParsed.year!))) {
          birthParsed = parsed;
        }
        if (isDeath &&
            (deathParsed == null ||
                (parsed.isComparableWith(deathParsed) &&
                    evYear > deathParsed.year!))) {
          deathParsed = parsed;
          deathEvent = ev;
        }
      }

      // 检查 1：出生年份晚于逝世年份 (严重矛盾 Error，仅限同纪元可比年份)
      if (birthParsed != null &&
          deathParsed != null &&
          birthParsed.isComparableWith(deathParsed) &&
          birthParsed.year! > deathParsed.year!) {
        final birthYear = birthParsed.year!;
        final deathYear = deathParsed.year!;
        issues.add(
          ConsistencyIssue(
            id: 'timeline_lifespan_inverted_${char.id}',
            ruleId: ruleId,
            category: category,
            severity: IssueSeverity.error,
            title: '生卒年时序矛盾',
            description:
                '角色 “${char.name}” 的记录出生年份 ($birthYear) 晚于逝世年份 ($deathYear)。',
            suggestion: '核实并修正该角色的生卒纪元年份，确保出生年份早于逝世年份。',
            evidence: '出生年份: $birthYear, 逝世年份: $deathYear',
            targetType: 'character',
            targetId: char.id,
            targetName: char.name,
          ),
        );
      }

      // 检查 2：普通生平事件发生于逝世之后 (逻辑警告 Warning，仅限同纪元可比年份)
      if (deathParsed != null) {
        final deathYear = deathParsed.year!;
        for (final (ev, parsed) in parsedEvents) {
          final isBirth =
              ev.category == 'birth' ||
              ev.title.contains('出生') ||
              ev.title.contains('诞生');
          final isDeathOrLegacy =
              ev.category == 'death' ||
              ev.title.contains('逝世') ||
              ev.title.contains('阵亡') ||
              ev.title.contains('纪念') ||
              ev.title.contains('追思') ||
              ev.title.contains('追封') ||
              ev.title.contains('遗产') ||
              ev.title.contains('冥诞');
          if (isBirth || isDeathOrLegacy) continue;

          if (parsed.isComparableWith(deathParsed) &&
              parsed.year! > deathYear) {
            final evYear = parsed.year!;
            issues.add(
              ConsistencyIssue(
                id: 'timeline_event_after_death_${ev.id}',
                ruleId: ruleId,
                category: category,
                severity: IssueSeverity.warning,
                title: '生平事件超出生存区间',
                description:
                    '事件 “${ev.title}” ($evYear 年) 发生在角色 “${char.name}” 逝世 ($deathYear 年) 之后。',
                suggestion: '检查事件所属年份是否正确，或者将该事件分类更改为追思纪念类事件。',
                evidence: '事件年份: $evYear, 逝世年份: $deathYear',
                targetType: 'timeline',
                targetId: ev.id,
                targetName: ev.title,
              ),
            );
          }
        }
      }

      // 检查 3：普通生平事件发生于出生之前 (逻辑警告 Warning，仅限同纪元可比年份)
      if (birthParsed != null) {
        final birthYear = birthParsed.year!;
        for (final (ev, parsed) in parsedEvents) {
          final isBirth =
              ev.category == 'birth' ||
              ev.title.contains('出生') ||
              ev.title.contains('诞生');
          final isOriginOrPrequel =
              ev.title.contains('前尘') ||
              ev.title.contains('前世') ||
              ev.title.contains('先祖') ||
              ev.title.contains('起源') ||
              ev.title.contains('预言') ||
              ev.title.contains('开天');
          if (isBirth || isOriginOrPrequel) continue;

          if (parsed.isComparableWith(birthParsed) &&
              parsed.year! < birthYear) {
            final evYear = parsed.year!;
            issues.add(
              ConsistencyIssue(
                id: 'timeline_event_before_birth_${ev.id}',
                ruleId: ruleId,
                category: category,
                severity: IssueSeverity.warning,
                title: '生平事件早于出生时间',
                description:
                    '事件 “${ev.title}” ($evYear 年) 发生在角色 “${char.name}” 出生 ($birthYear 年) 之前。',
                suggestion: '检查事件所属年份是否早于出生年份，或者在事件说明中注明其前置背景属性。',
                evidence: '事件年份: $evYear, 出生年份: $birthYear',
                targetType: 'timeline',
                targetId: ev.id,
                targetName: ev.title,
              ),
            );
          }
        }
      }

      // 检查 4：角色状态为正常/存活 (status == 0)，但在编年史中有确凿逝世事件 (逻辑警告 Warning)
      if (char.status == 0 && deathEvent != null) {
        issues.add(
          ConsistencyIssue(
            id: 'timeline_alive_with_death_event_${char.id}',
            ruleId: ruleId,
            category: category,
            severity: IssueSeverity.warning,
            title: '存活状态与死亡事件矛盾',
            description:
                '角色 “${char.name}” 当前人设状态标记为正常/存活，但编年史中记录了确凿逝世事件 “${deathEvent.title}”。',
            suggestion: '若该角色已在故事线中阵亡，建议将人设状态修改为“已故”；若属于假死或失踪，建议在事件或人设中补充说明。',
            evidence:
                '角色人设状态: 存活, 编年事件: “${deathEvent.title}” (${deathEvent.year})',
            targetType: 'character',
            targetId: char.id,
            targetName: char.name,
          ),
        );
      }

      // 检查 5：超常生存周期/事件跨度友好提示 (设定建议 Info，仅限同纪元可比年份)
      if (birthParsed != null) {
        int? endYear;
        if (deathParsed != null && birthParsed.isComparableWith(deathParsed)) {
          endYear = deathParsed.year!;
        } else {
          for (final (_, parsed) in parsedEvents) {
            if (!birthParsed.isComparableWith(parsed)) continue;
            final y = parsed.year!;
            if (endYear == null || y > endYear) {
              endYear = y;
            }
          }
        }
        if (endYear != null) {
          final birthYear = birthParsed.year!;
          final span = endYear - birthYear;
          if (span > 200) {
            final desc = char.description.toLowerCase();
            final hasImmortalKeywords =
                _immortalKeywords.any((kw) => desc.contains(kw)) ||
                _aiTokenRegex.hasMatch(desc);

            if (!hasImmortalKeywords) {
              issues.add(
                ConsistencyIssue(
                  id: 'timeline_extended_lifespan_${char.id}',
                  ruleId: ruleId,
                  category: category,
                  severity: IssueSeverity.info,
                  title: '角色活动时间跨度较长',
                  description:
                      '角色 “${char.name}” 的生命跨度达 $span 年 (约 $birthYear 年 ~ $endYear 年)，若设定为凡人可能存在笔误。',
                  suggestion:
                      '若该角色属于仙神、长生种或跨时代穿越者，建议在小传中补充寿命设定；若为普通人类，请核对纪元年份。',
                  evidence: '活动跨度: $span 年 (出生 $birthYear ~ 截止 $endYear)',
                  targetType: 'character',
                  targetId: char.id,
                  targetName: char.name,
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
