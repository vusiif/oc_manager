import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/world_analytics_engine.dart';
import '../../core/constants/character_status.dart';
import '../../core/design/ui/ui.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/database_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/lore_provider.dart';
import '../../providers/relation_provider.dart';
import '../../providers/timeline_provider.dart';
import '../shell/shell_navigation.dart';

/// 3.0 World statistics dialog (`e3-01`: 统计).
class WorldAnalyticsDialog extends ConsumerStatefulWidget {
  final int worldId;
  final String worldName;
  final void Function(int characterId)? onOpenCharacter;

  const WorldAnalyticsDialog({
    super.key,
    required this.worldId,
    required this.worldName,
    this.onOpenCharacter,
  });

  static Future<void> show(
    BuildContext context, {
    required int worldId,
    required String worldName,
    void Function(int characterId)? onOpenCharacter,
  }) {
    return showUiDialog<void>(
      context: context,
      builder: (_) => WorldAnalyticsDialog(
        worldId: worldId,
        worldName: worldName,
        onOpenCharacter: onOpenCharacter,
      ),
    );
  }

  @override
  ConsumerState<WorldAnalyticsDialog> createState() =>
      _WorldAnalyticsDialogState();
}

class _WorldAnalyticsDialogState extends ConsumerState<WorldAnalyticsDialog> {
  Map<int, List<int>> _characterGroupMap = {};
  bool _loadingGroups = true;

  @override
  void initState() {
    super.initState();
    _loadGroupMappings();
  }

  Future<void> _loadGroupMappings() async {
    try {
      final db = ref.read(databaseProvider);
      final rows = await db.select(db.characterGroups).get();
      final map = <int, List<int>>{};
      for (final r in rows) {
        map.putIfAbsent(r.characterId, () => []).add(r.groupId);
      }
      if (mounted) {
        setState(() {
          _characterGroupMap = map;
          _loadingGroups = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingGroups = false);
      }
    }
  }

  void _openCharacter(Character character) {
    final callback = widget.onOpenCharacter;
    if (callback != null) {
      Navigator.of(context).maybePop();
      callback(character.id);
      return;
    }
    closeAndOpenShellTarget(
      context,
      ShellTarget.character(widget.worldId, character.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final characters =
        ref.watch(charactersByWorldProvider(widget.worldId)).value ??
        const <Character>[];
    final relations =
        ref.watch(relationsByWorldProvider(widget.worldId)).value ??
        const <Relation>[];
    final groups =
        ref.watch(groupsByWorldProvider(widget.worldId)).value ??
        const <Group>[];
    final loreEntities =
        ref.watch(loreEntitiesByWorldProvider(widget.worldId)).value ??
        const <LoreEntity>[];
    final timelineEvents =
        ref.watch(worldTimelineEventsProvider(widget.worldId)).value ??
        const <TimelineEvent>[];

    final data = WorldAnalyticsEngine.analyze(
      characters: characters,
      relations: relations,
      groups: groups,
      characterGroupMap: _characterGroupMap,
    );

    final finalizedCount = characters
        .where((ch) => ch.status == CharacterCreationStatus.finalized.code)
        .length;

    return UiDialog(
      title: '统计',
      large: true,
      body: _loadingGroups
          ? const UiDelayedLoading(
              placeholder: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiSkeleton(height: 54),
                  SizedBox(height: AppUiSpace.s22),
                  UiSkeleton(height: 120),
                ],
              ),
            )
          : data.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s8),
              child: Text('有了人物以后，这里会显示写作进度和关系情况。', style: AppUiType.body(c)),
            )
          : _buildContent(
              context,
              c: c,
              data: data,
              characters: characters,
              groups: groups,
              finalizedCount: finalizedCount,
              loreCount: loreEntities.length,
              eventCount: timelineEvents.length,
            ),
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required AppUiColors c,
    required WorldAnalyticsData data,
    required List<Character> characters,
    required List<Group> groups,
    required int finalizedCount,
    required int loreCount,
    required int eventCount,
  }) {
    final totalChars = characters.length;

    // 1. Creation stage rows (fixed prototype order: 草稿, 设定中, 定稿, 归档).
    final statusRows = [
      for (final status in CharacterCreationStatus.all)
        (
          label: status.label,
          count: characters.where((ch) => ch.status == status.code).length,
        ),
    ];

    // 2. Group rows (world groups in order).
    final groupRows = [
      for (final g in groups)
        (
          label: g.name,
          count: characters
              .where(
                (ch) => (_characterGroupMap[ch.id] ?? const []).contains(g.id),
              )
              .length,
        ),
    ];

    // 3. Gender rows (女, 男, custom non-empty genders if any, 没有填).
    final femaleCount = characters
        .where((ch) => ch.gender.trim() == '女')
        .length;
    final maleCount = characters.where((ch) => ch.gender.trim() == '男').length;
    final emptyGenderCount = characters
        .where((ch) => ch.gender.trim().isEmpty)
        .length;
    final otherGenders = <String, int>{};
    for (final ch in characters) {
      final g = ch.gender.trim();
      if (g.isNotEmpty && g != '女' && g != '男') {
        otherGenders[g] = (otherGenders[g] ?? 0) + 1;
      }
    }
    final genderRows = <({String label, int count})>[
      (label: '女', count: femaleCount),
      (label: '男', count: maleCount),
      for (final e in otherGenders.entries) (label: e.key, count: e.value),
      (label: '没有填', count: emptyGenderCount),
    ];

    // 4. Top relationship hubs (up to 4 with >= 1 relation) and isolated list.
    final topHubs = data.centralityRanking
        .where((item) => item.totalDegree > 0)
        .take(4)
        .toList();
    final isolated = data.centralityRanking
        .where((item) => item.totalDegree == 0)
        .map((item) => item.character)
        .toList();

    final statusSection = _StatSection(
      title: '写到哪一步了',
      child: _BarList(rows: statusRows, total: totalChars),
    );
    final groupSection = _StatSection(
      title: '分组',
      child: groupRows.isEmpty
          ? Text('还没有建分组', style: AppUiType.body(c, color: c.mute))
          : _BarList(rows: groupRows, total: totalChars),
    );
    final genderSection = _StatSection(
      title: '性别',
      child: _BarList(rows: genderRows, total: totalChars),
    );
    final hubsSection = topHubs.isNotEmpty
        ? _StatSection(
            title: '关系最多的人',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final hub in topHubs)
                  _HubPersonRow(
                    character: hub.character,
                    relationCount: hub.totalDegree,
                    onTap: () => _openCharacter(hub.character),
                  ),
              ],
            ),
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final isBigText = MediaQuery.textScalerOf(context).scale(14) > 16;
        final threeCols = maxW >= 740 && !isBigText;
        final twoCols = !threeCols && maxW >= 540;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BigNumbersGrid(
              maxWidth: maxW,
              items: [
                (value: '$totalChars', label: '个人物'),
                (value: '$finalizedCount', label: '个已定稿'),
                (value: '${data.totalRelations}', label: '条关系'),
                (value: '$loreCount', label: '个词条'),
                (value: '$eventCount', label: '件大事'),
              ],
            ),
            const SizedBox(height: AppUiSpace.s22),
            if (threeCols) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: statusSection),
                  const SizedBox(width: AppUiSpace.s32),
                  Expanded(child: groupSection),
                  const SizedBox(width: AppUiSpace.s32),
                  Expanded(child: genderSection),
                ],
              ),
              if (hubsSection != null) ...[
                const SizedBox(height: AppUiSpace.s22),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: hubsSection),
                    const SizedBox(width: AppUiSpace.s32),
                    const Expanded(child: SizedBox.shrink()),
                    const SizedBox(width: AppUiSpace.s32),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ] else if (twoCols) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: statusSection),
                  const SizedBox(width: AppUiSpace.s32),
                  Expanded(child: groupSection),
                ],
              ),
              const SizedBox(height: AppUiSpace.s22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: genderSection),
                  const SizedBox(width: AppUiSpace.s32),
                  Expanded(child: hubsSection ?? const SizedBox.shrink()),
                ],
              ),
            ] else ...[
              statusSection,
              const SizedBox(height: AppUiSpace.s22),
              groupSection,
              const SizedBox(height: AppUiSpace.s22),
              genderSection,
              if (hubsSection != null) ...[
                const SizedBox(height: AppUiSpace.s22),
                hubsSection,
              ],
            ],
            if (isolated.isNotEmpty) ...[
              const SizedBox(height: AppUiSpace.s22),
              Text(
                '还没有和任何人建立关系：${isolated.map((ch) => ch.name).join('、')}',
                style: AppUiType.body(c, color: c.mute),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _BigNumbersGrid extends StatelessWidget {
  final double maxWidth;
  final List<({String value, String label})> items;

  const _BigNumbersGrid({required this.maxWidth, required this.items});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final cols = maxWidth >= 560 ? items.length : (maxWidth >= 290 ? 3 : 2);
    const gap = 14.0;
    final itemWidth = (maxWidth - gap * (cols - 1)) / cols;

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final item in items)
          SizedBox(
            width: itemWidth > 0 ? itemWidth : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.value,
                  style: TextStyle(
                    fontSize: 32,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(item.label, style: AppUiType.body(c)),
              ],
            ),
          ),
      ],
    );
  }
}

class _StatSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _StatSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppUiType.sectionTitle(c)),
        const SizedBox(height: AppUiSpace.s14),
        child,
      ],
    );
  }
}

class _BarList extends StatelessWidget {
  final List<({String label, int count})> rows;
  final int total;

  const _BarList({required this.rows, required this.total});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final denom = total > 0 ? total : 1;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final labelWidth = (84 * scale).clamp(84.0, 118.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  rows[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppUiType.body(c),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: c.fill),
                      child: rows[i].count > 0
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: (rows[i].count / denom).clamp(
                                  0.04,
                                  1.0,
                                ),
                                heightFactor: 1.0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: c.pri,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 28,
                child: Text(
                  '${rows[i].count}',
                  textAlign: TextAlign.right,
                  style: AppUiType.body(c),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _HubPersonRow extends StatefulWidget {
  final Character character;
  final int relationCount;
  final VoidCallback onTap;

  const _HubPersonRow({
    required this.character,
    required this.relationCount,
    required this.onTap,
  });

  @override
  State<_HubPersonRow> createState() => _HubPersonRowState();
}

class _HubPersonRowState extends State<_HubPersonRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Semantics(
      button: true,
      label: '${widget.character.name}，${widget.relationCount} 条关系',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: UiFocusRing(
            show: _focused,
            borderRadius: AppUiRadius.button,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _hovered ? c.fill : Colors.transparent,
                borderRadius: AppUiRadius.brButton,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: UiAvatar(
                          isDraft: CharacterCreationStatus.isDraft(
                            widget.character.status,
                          ),
                          avatarPath: widget.character.avatarPath,
                          name: widget.character.name,
                          size: 44,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.character.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.body(c, weight: FontWeight.w600),
                            ),
                            Text(
                              '${widget.relationCount} 条关系',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppUiType.caption(c),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
