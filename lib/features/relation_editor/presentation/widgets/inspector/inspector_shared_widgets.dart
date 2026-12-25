import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../../../../../core/design/design_tokens.dart';
import '../../../analysis/pedigree_alias_planner.dart';
import '../../../analysis/pedigree_analyzer.dart';
import '../../../domain/editor_state.dart';
import '../../../domain/graph_document.dart';
import '../../../domain/relation_constants.dart' show familyRelationTypes;

/// Memoizes [PedigreeAnalyzer.analyze] and [PedigreeAliasPlanner.plan] across
/// widget rebuilds, invalidating ONLY when the underlying [GraphDocument] or
/// alias configuration changes.
class PedigreeAnalysisCache {
  GraphDocument? _cachedAnalysisDoc;
  PedigreeAnalysisResult? _cachedAnalysis;

  GraphDocument? _cachedAliasDoc;
  bool? _cachedEnableAliases;
  Set<int>? _cachedForcedIds;
  PedigreeAliasPlan? _cachedAliasPlan;

  PedigreeAnalysisResult? getAnalysis(GraphDocument doc) {
    if (doc.nodes.isEmpty) return null;
    if (identical(_cachedAnalysisDoc, doc) && _cachedAnalysis != null) {
      return _cachedAnalysis;
    }
    final result = PedigreeAnalyzer.analyze(
      characterIds: doc.nodes.keys,
      edges: doc.placedEdges,
    );
    _cachedAnalysisDoc = doc;
    _cachedAnalysis = result;
    return result;
  }

  PedigreeAliasPlan getAliasPlan(
    GraphDocument doc,
    EditorSessionState session,
  ) {
    if (!session.enablePedigreeAliases || doc.nodes.isEmpty) {
      return PedigreeAliasPlan.empty;
    }
    if (identical(_cachedAliasDoc, doc) &&
        _cachedEnableAliases == session.enablePedigreeAliases &&
        setEquals(_cachedForcedIds, session.forcedAliasCharacterIds) &&
        _cachedAliasPlan != null) {
      return _cachedAliasPlan!;
    }
    final analysis = getAnalysis(doc)!;
    final plan = PedigreeAliasPlanner.plan(
      characterIds: doc.nodes.keys,
      edges: doc.placedEdges,
      analysis: analysis,
      forcedAliasCharacterIds: session.forcedAliasCharacterIds,
    );
    _cachedAliasDoc = doc;
    _cachedEnableAliases = session.enablePedigreeAliases;
    _cachedForcedIds = session.forcedAliasCharacterIds;
    _cachedAliasPlan = plan;
    return plan;
  }
}

/// Shared 10-symbol pedigree legend used in both the overview legend and
/// diagnostics card.
class PedigreeLegendWrap extends StatelessWidget {
  const PedigreeLegendWrap({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rose = isDark ? const Color(0xFFFB7185) : const Color(0xFFF43F5E);
    final gold = isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);
    final crossGen = isDark ? const Color(0xFFE879F9) : const Color(0xFFC026D3);
    final teal = isDark ? const Color(0xFF22D3EE) : const Color(0xFF0891B2);

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        const _LegendItem(symbol: '□', label: '男', color: AppColors.genderMale),
        const _LegendItem(
          symbol: '○',
          label: '女',
          color: AppColors.genderFemale,
        ),
        const _LegendItem(
          symbol: '◇',
          label: '其他',
          color: AppColors.genderOther,
        ),
        const _LegendItem(symbol: '◌①', label: '分身', color: AppColors.brand),
        _LegendItem(symbol: '—', label: '配偶', color: rose),
        _LegendItem(symbol: '=', label: '近亲', color: rose),
        _LegendItem(symbol: '↓', label: '亲子', color: gold),
        _LegendItem(symbol: '╌', label: '跨代', color: crossGen),
        _LegendItem(symbol: '⚥', label: '性转', color: teal),
        const _LegendItem(symbol: '↻', label: '自环', color: AppColors.warning),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final String symbol;
  final String label;
  final Color color;

  const _LegendItem({
    required this.symbol,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          symbol,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
        const SizedBox(width: 3),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

/// Arranges action buttons in balanced 2-column rows, expanding an odd trailing
/// button to full width.
class InspectorBalancedButtons extends StatelessWidget {
  final List<Widget> buttons;

  const InspectorBalancedButtons({super.key, required this.buttons});

  @override
  Widget build(BuildContext context) {
    if (buttons.isEmpty) return const SizedBox.shrink();
    final rows = <Widget>[];
    for (int i = 0; i < buttons.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: AppSpacing.sm));
      if (i + 1 < buttons.length) {
        rows.add(
          Row(
            children: [
              Expanded(child: buttons[i]),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: buttons[i + 1]),
            ],
          ),
        );
      } else {
        rows.add(SizedBox(width: double.infinity, child: buttons[i]));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class InspectorDiagnosticBadge extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const InspectorDiagnosticBadge({
    super.key,
    required this.label,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 1,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusSm,
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.ads_click, size: 12, color: color),
          ],
        ],
      ),
    );

    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.radiusSm,
      child: child,
    );
  }
}

class InspectorMetricChip extends StatelessWidget {
  final String label;
  final String value;

  const InspectorMetricChip({
    super.key,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: AppRadius.radiusSm,
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}

class InspectorFamilyRoleCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String emptyHint;
  final List<Widget> chips;
  final VoidCallback? onAdd;

  const InspectorFamilyRoleCard({
    super.key,
    required this.title,
    required this.icon,
    required this.emptyHint,
    required this.chips,
    this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: AppRadius.radiusMd,
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: AppColors.brand),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  '$title (${chips.length})',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onAdd != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                  ),
                  onPressed: onAdd,
                  icon: const Icon(Icons.add, size: 15),
                  label: const Text('添加', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          if (chips.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                emptyHint,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).hintColor,
                ),
              ),
            )
          else ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(spacing: 6, runSpacing: 4, children: chips),
          ],
        ],
      ),
    );
  }
}

class InspectorRelatedEdgeTile extends StatelessWidget {
  final GraphEdgeData edge;
  final int characterId;
  final Map<int, String> charMap;
  final ValueChanged<int> onSelectEdge;

  const InspectorRelatedEdgeTile({
    super.key,
    required this.edge,
    required this.characterId,
    required this.charMap,
    required this.onSelectEdge,
  });

  @override
  Widget build(BuildContext context) {
    final isOutgoing = edge.fromCharacterId == characterId;
    final otherId = isOutgoing ? edge.toCharacterId : edge.fromCharacterId;
    final otherName = charMap[otherId] ?? '#$otherId';
    final isFamily =
        edge.isFamilyEdge || familyRelationTypes.contains(edge.relationType);
    final noteSuffix = edge.note != null && edge.note!.isNotEmpty
        ? ' · ${edge.note}'
        : '';

    final String titleText;
    final String subtitleText;
    if (edge.fromCharacterId == edge.toCharacterId) {
      titleText = '↻ $otherName';
      subtitleText = '${edge.relationType} · 自回环$noteSuffix';
    } else if (isFamily) {
      if (edge.isBidirectional) {
        titleText = '↔ $otherName';
        subtitleText = '${edge.relationType}（双向未分长幼，点此改为单向）$noteSuffix';
      } else {
        titleText = isOutgoing ? '子女：$otherName' : '父母：$otherName';
        subtitleText = '${edge.relationType} · 父母 → 子女$noteSuffix';
      }
    } else {
      final arrow = edge.isBidirectional ? '↔' : (isOutgoing ? '→' : '←');
      titleText = '$arrow $otherName';
      subtitleText = '${edge.relationType}$noteSuffix';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        dense: true,
        title: Text(titleText, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          subtitleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right, size: 16),
        onTap: () => onSelectEdge(edge.relationId),
      ),
    );
  }
}

class InspectorFilterSection extends StatelessWidget {
  final GraphDocument doc;
  final EditorFilterState filter;
  final ValueChanged<EditorFilterState> onUpdateFilter;
  final VoidCallback onClearFilter;

  const InspectorFilterSection({
    super.key,
    required this.doc,
    required this.filter,
    required this.onUpdateFilter,
    required this.onClearFilter,
  });

  @override
  Widget build(BuildContext context) {
    final relationTypes =
        doc.workspaceEdges.map((e) => e.relationType).toSet().toList()..sort();
    final selectedGroupId = doc.worldGroups.any((g) => g.id == filter.groupId)
        ? filter.groupId
        : null;
    final selectedRelationType = relationTypes.contains(filter.relationType)
        ? filter.relationType
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '视图筛选',
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (filter.hasActiveFilter)
              TextButton(onPressed: onClearFilter, child: const Text('重置')),
          ],
        ),
        if (doc.worldGroups.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          DropdownButtonFormField<int?>(
            key: ValueKey('group_$selectedGroupId'),
            initialValue: selectedGroupId,
            isDense: true,
            decoration: const InputDecoration(
              labelText: '按分组筛选',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('全部分组')),
              for (final group in doc.worldGroups)
                DropdownMenuItem<int?>(
                  value: group.id,
                  child: Text(group.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (gid) => onUpdateFilter(
              filter.copyWith(groupId: gid, clearGroupId: gid == null),
            ),
          ),
        ],
        if (relationTypes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<String?>(
            key: ValueKey('rel_$selectedRelationType'),
            initialValue: selectedRelationType,
            isDense: true,
            decoration: const InputDecoration(
              labelText: '按关系类型筛选',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('全部关系')),
              for (final type in relationTypes)
                DropdownMenuItem<String?>(
                  value: type,
                  child: Text(type, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (type) => onUpdateFilter(
              filter.copyWith(
                relationType: type,
                clearRelationType: type == null,
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            ChoiceChip(
              label: const Text('全部状态', style: TextStyle(fontSize: 12)),
              selected: filter.status == null,
              onSelected: (_) =>
                  onUpdateFilter(filter.copyWith(clearStatus: true)),
            ),
            ChoiceChip(
              label: const Text('正式', style: TextStyle(fontSize: 12)),
              selected: filter.status == 0,
              onSelected: (_) => onUpdateFilter(filter.copyWith(status: 0)),
            ),
            ChoiceChip(
              label: const Text('草稿', style: TextStyle(fontSize: 12)),
              selected: filter.status == 1,
              onSelected: (_) => onUpdateFilter(filter.copyWith(status: 1)),
            ),
          ],
        ),
      ],
    );
  }
}
