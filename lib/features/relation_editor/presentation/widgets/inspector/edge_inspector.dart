import 'package:material_ui/material_ui.dart';

import '../../../../../core/design/design_tokens.dart';
import '../../../domain/graph_document.dart';
import '../../../domain/pedigree_gender_rules.dart';
import '../../../domain/relation_constants.dart'
    show defaultRelationTypes, familyRelationTypes;
import '../../../rendering/relation_style_helper.dart';

/// Relation-edge and family-group inspector sections.
class EdgeInspector extends StatelessWidget {
  final GraphDocument doc;
  final Set<int> selectedEdgeIds;
  final bool isFamilyGroupSelected;
  final bool isDark;
  final ValueChanged<int> onSelectEdge;
  final void Function(GraphEdgeData previous, GraphEdgeData next)
  onUpdateRelation;
  final ValueChanged<GraphEdgeData> onOpenEditRelationDialog;
  final VoidCallback onDeleteSelectedEdges;

  const EdgeInspector({
    super.key,
    required this.doc,
    required this.selectedEdgeIds,
    required this.isFamilyGroupSelected,
    required this.isDark,
    required this.onSelectEdge,
    required this.onUpdateRelation,
    required this.onOpenEditRelationDialog,
    required this.onDeleteSelectedEdges,
  });

  @override
  Widget build(BuildContext context) {
    if (isFamilyGroupSelected && selectedEdgeIds.isNotEmpty) {
      return _buildFamilyGroupSection(context);
    }

    final selected = doc.allEdges
        .where((e) => selectedEdgeIds.contains(e.relationId))
        .toList(growable: false);
    if (selected.isEmpty) return const SizedBox.shrink();

    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final charById = {for (final c in doc.allCharacters) c.id: c};
    final edge = selected.first;
    final fromGender = charById[edge.fromCharacterId]?.gender ?? '';
    final toGender = charById[edge.toCharacterId]?.gender ?? '';
    final isSelfLoop = edge.fromCharacterId == edge.toCharacterId;
    final fromName =
        charMap[edge.fromCharacterId] ?? '#${edge.fromCharacterId}';
    final toName = charMap[edge.toCharacterId] ?? '#${edge.toCharacterId}';
    final relColor = RelationStyleHelper.getRelationColor(
      edge.relationType,
      isBidirectional: edge.isBidirectional,
      isDark: isDark,
    );

    if (doc.workspaceMode == GraphWorkspaceMode.family) {
      return _buildFamilyEdgeSection(
        context,
        edge: edge,
        fromName: fromName,
        toName: toName,
        fromGender: fromGender,
        toGender: toGender,
        isSelfLoop: isSelfLoop,
        relColor: relColor,
      );
    }

    return _buildRelationEdgeSection(
      context,
      edge: edge,
      fromName: fromName,
      toName: toName,
      isSelfLoop: isSelfLoop,
      relColor: relColor,
    );
  }

  Widget _buildRelationEdgeSection(
    BuildContext context, {
    required GraphEdgeData edge,
    required String fromName,
    required String toName,
    required bool isSelfLoop,
    required Color relColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: relColor.withValues(alpha: 0.12),
            borderRadius: AppRadius.radiusMd,
            border: Border.all(color: relColor.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isSelfLoop
                    ? '$fromName ↻ $fromName（自回环）'
                    : (familyRelationTypes.contains(edge.relationType) &&
                              !edge.isBidirectional
                          ? '父母：$fromName → 子女：$toName'
                          : '$fromName ${edge.isBidirectional ? "↔" : "→"} $toName'),
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                edge.relationType,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: relColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (!doc.isWorldLocked) ...[
          Text('快速切换类型', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final type in defaultRelationTypes)
                ChoiceChip(
                  label: Text(type, style: const TextStyle(fontSize: 12)),
                  selected: edge.relationType == type,
                  onSelected: (_) {
                    if (edge.relationType != type) {
                      onUpdateRelation(
                        edge,
                        edge.copyWith(
                          relationType: type,
                          isBidirectional: familyRelationTypes.contains(type)
                              ? false
                              : edge.isBidirectional,
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('双向关系'),
            value: edge.isBidirectional,
            onChanged: (v) =>
                onUpdateRelation(edge, edge.copyWith(isBidirectional: v)),
          ),
          if (!isSelfLoop)
            OutlinedButton.icon(
              onPressed: () => onUpdateRelation(
                edge,
                edge.copyWith(
                  fromCharacterId: edge.toCharacterId,
                  toCharacterId: edge.fromCharacterId,
                ),
              ),
              icon: const Icon(Icons.swap_horiz, size: 18),
              label: const Text('反转箭头方向'),
            ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (edge.note != null && edge.note!.isNotEmpty) ...[
          Text('备注', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(edge.note!, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
        ],
        if (!doc.isWorldLocked) ...[
          FilledButton.tonalIcon(
            onPressed: () => onOpenEditRelationDialog(edge),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('编辑类型与备注'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: onDeleteSelectedEdges,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('删除关系'),
          ),
        ],
      ],
    );
  }

  Widget _buildFamilyEdgeSection(
    BuildContext context, {
    required GraphEdgeData edge,
    required String fromName,
    required String toName,
    required String fromGender,
    required String toGender,
    required bool isSelfLoop,
    required Color relColor,
  }) {
    final summary = PedigreeGenderRules.describeNaturalEdge(
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      edge: edge,
    );
    final options = PedigreeGenderRules.buildNaturalRelationOptions(
      fromName: fromName,
      toName: toName,
      fromGender: fromGender,
      toGender: toGender,
      isSelfLoop: isSelfLoop,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: relColor.withValues(alpha: 0.12),
            borderRadius: AppRadius.radiusMd,
            border: Border.all(color: relColor.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                summary,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: relColor.withValues(alpha: 0.2),
                      borderRadius: AppRadius.radiusSm,
                    ),
                    child: Text(
                      edge.relationType,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: relColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (edge.isParentChildEdge &&
                      edge.isBidirectional &&
                      !isSelfLoop)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.2),
                        borderRadius: AppRadius.radiusSm,
                      ),
                      child: Text(
                        '未分长幼',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (!doc.isWorldLocked) ...[
          Text(
            '点击切换关系',
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final opt in options)
            Builder(
              builder: (context) {
                final isSelected =
                    !opt.reversed &&
                    edge.relationType == opt.relationType &&
                    edge.isBidirectional == opt.isBidirectional;
                return Card(
                  margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.radiusMd,
                    side: BorderSide(
                      color: isSelected
                          ? AppColors.brand
                          : Theme.of(context).dividerColor,
                      width: isSelected ? 1.5 : 0.8,
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    selected: isSelected,
                    title: Text(
                      opt.title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      opt.subtitle,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Icon(
                      isSelected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: isSelected ? AppColors.brand : null,
                    ),
                    onTap: () {
                      final nextFrom = opt.reversed
                          ? edge.toCharacterId
                          : edge.fromCharacterId;
                      final nextTo = opt.reversed
                          ? edge.fromCharacterId
                          : edge.toCharacterId;
                      onUpdateRelation(
                        edge,
                        edge.copyWith(
                          fromCharacterId: nextFrom,
                          toCharacterId: nextTo,
                          relationType: opt.relationType,
                          isBidirectional: opt.isBidirectional,
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
            title: Text(
              '更多设置（备注 / 自定义）',
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            children: [
              if (edge.note != null && edge.note!.isNotEmpty) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '备注：${edge.note!}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => onOpenEditRelationDialog(edge),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('编辑称谓与备注'),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: onDeleteSelectedEdges,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('删除关系'),
          ),
        ] else if (edge.note != null && edge.note!.isNotEmpty) ...[
          Text('备注', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(edge.note!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }

  Widget _buildFamilyGroupSection(BuildContext context) {
    final members = doc.allEdges
        .where((e) => selectedEdgeIds.contains(e.relationId))
        .toList(growable: false);
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final parentIds = {for (final e in members) e.fromCharacterId}.toList();
    final childIds = {for (final e in members) e.toCharacterId}.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '父母 (${parentIds.length})',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final pid in parentIds)
              Chip(label: Text(charMap[pid] ?? '#$pid')),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '子女 (${childIds.length})',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final cid in childIds)
              Chip(label: Text(charMap[cid] ?? '#$cid')),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '成员关系 (${members.length})',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final edge in members)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              '父母 ${charMap[edge.fromCharacterId] ?? "#"} → 子女 ${charMap[edge.toCharacterId] ?? "#"}',
            ),
            subtitle: Text(edge.relationType),
            trailing: const Icon(Icons.chevron_right, size: 16),
            onTap: () => onSelectEdge(edge.relationId),
          ),
        if (!doc.isWorldLocked) ...[
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: onDeleteSelectedEdges,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('删除整个家谱组'),
          ),
        ],
      ],
    );
  }
}
