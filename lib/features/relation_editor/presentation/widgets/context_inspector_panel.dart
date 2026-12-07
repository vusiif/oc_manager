import 'package:flutter/material.dart';

import '../../../../core/design/components/oc_avatar.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../relation/painters/relation_style_helper.dart';
import '../../../relation/relation_edit_dialogs.dart' show defaultRelationTypes;
import '../../../relation/widgets/relation_selection_helper.dart'
    show NodeAlignMode;
import '../../domain/editor_state.dart';
import '../../domain/graph_document.dart';

/// Contextual right-side (desktop) / bottom-sheet (mobile) inspector panel
/// displaying canvas overview, single character, single relation, family group,
/// or multi-selection controls.
class ContextInspectorPanel extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final bool isBottomSheet;
  final VoidCallback? onClose;
  final ValueChanged<EditorNodeViewMode> onChangeViewMode;
  final VoidCallback onFitAll;
  final VoidCallback onFitSelection;
  final VoidCallback onOpenFamilyDialog;
  final ValueChanged<int> onOpenCharacterProfile;
  final ValueChanged<int> onLocateCharacter;
  final ValueChanged<int> onStartConnectFromNode;
  final VoidCallback onRemoveSelectedNodes;
  final ValueChanged<NodeAlignMode> onAlignNodes;
  final ValueChanged<int> onSelectEdge;
  final void Function(GraphEdgeData previous, GraphEdgeData next)
  onUpdateRelation;
  final ValueChanged<GraphEdgeData> onOpenEditRelationDialog;
  final VoidCallback onDeleteSelectedEdges;
  final ValueChanged<EditorFilterState> onUpdateFilter;
  final VoidCallback onClearFilter;
  final VoidCallback onOpenAutoLayout;
  final VoidCallback onOpenPathFinder;
  final VoidCallback onOpenExport;

  const ContextInspectorPanel({
    super.key,
    required this.renderNotifier,
    this.isBottomSheet = false,
    this.onClose,
    required this.onChangeViewMode,
    required this.onFitAll,
    required this.onFitSelection,
    required this.onOpenFamilyDialog,
    required this.onOpenCharacterProfile,
    required this.onLocateCharacter,
    required this.onStartConnectFromNode,
    required this.onRemoveSelectedNodes,
    required this.onAlignNodes,
    required this.onSelectEdge,
    required this.onUpdateRelation,
    required this.onOpenEditRelationDialog,
    required this.onDeleteSelectedEdges,
    required this.onUpdateFilter,
    required this.onClearFilter,
    required this.onOpenAutoLayout,
    required this.onOpenPathFinder,
    required this.onOpenExport,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkSidebar : AppColors.lightSidebar;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Material(
      color: bgColor,
      child: Container(
        width: isBottomSheet ? null : 300.0,
        decoration: BoxDecoration(
          border: isBottomSheet
              ? null
              : Border(left: BorderSide(color: borderColor)),
        ),
        child: ValueListenableBuilder<CanvasRenderState>(
          valueListenable: renderNotifier,
          builder: (context, state, _) {
            final doc = state.document;
            final session = state.session;
            final selectedNodeIds = session.selectedNodeIds;
            final selectedEdgeIds = session.selectedEdgeIds;
            final isFamily = session.selectedFamilyGroupKey != null;

            final String headerTitle;
            if (selectedNodeIds.length > 1) {
              headerTitle = '多选 (${selectedNodeIds.length} 人物)';
            } else if (selectedNodeIds.length == 1) {
              headerTitle = '人物属性';
            } else if (isFamily && selectedEdgeIds.isNotEmpty) {
              headerTitle = '家谱分组';
            } else if (selectedEdgeIds.length == 1) {
              headerTitle = '关系属性';
            } else if (selectedEdgeIds.length > 1) {
              headerTitle = '已选 ${selectedEdgeIds.length} 条关系';
            } else {
              headerTitle = '画布概览';
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.xs,
                    AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          headerTitle,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (onClose != null)
                        IconButton(
                          tooltip: isBottomSheet ? '关闭检查器' : '隐藏属性检查器',
                          visualDensity: VisualDensity.compact,
                          onPressed: onClose,
                          icon: Icon(
                            isBottomSheet ? Icons.close : Icons.chevron_right,
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      if (selectedNodeIds.length > 1)
                        _buildMultiNodeSection(context, doc, selectedNodeIds)
                      else if (selectedNodeIds.length == 1)
                        _buildSingleNodeSection(
                          context,
                          doc,
                          selectedNodeIds.first,
                        )
                      else if (isFamily && selectedEdgeIds.isNotEmpty)
                        _buildFamilyGroupSection(context, doc, selectedEdgeIds)
                      else if (selectedEdgeIds.isNotEmpty)
                        _buildEdgeSection(context, doc, selectedEdgeIds, isDark)
                      else
                        _buildCanvasOverviewSection(context, doc, session),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCanvasOverviewSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          doc.worldName.isEmpty ? '世界观 #${doc.worldId}' : doc.worldName,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '画布：${doc.canvasName}${doc.isWorldLocked ? "（只读锁定）" : ""}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _MetricChip(label: '已放置', value: '${doc.nodes.length}'),
            _MetricChip(label: '总人物', value: '${doc.allCharacters.length}'),
            _MetricChip(label: '可见关系', value: '${doc.placedEdges.length}'),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '节点显示模式',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final mode in EditorNodeViewMode.values)
              ChoiceChip(
                label: Text(mode.label, style: const TextStyle(fontSize: 12)),
                selected: session.nodeViewMode == mode,
                onSelected: (_) => onChangeViewMode(mode),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton.tonalIcon(
          onPressed: onFitAll,
          icon: const Icon(Icons.fit_screen_outlined, size: 18),
          label: const Text('适应全部节点'),
        ),
        if (!doc.isWorldLocked && doc.allCharacters.length >= 2) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onOpenFamilyDialog,
            icon: const Icon(Icons.account_tree_outlined, size: 18),
            label: const Text('添加家谱亲子关系'),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        _buildFilterSection(context, doc, session),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '智能排布与导出',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            if (!doc.isWorldLocked && doc.nodes.length >= 2)
              OutlinedButton.icon(
                onPressed: onOpenAutoLayout,
                icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 16),
                label: const Text('自动布局'),
              ),
            if (doc.allCharacters.length >= 2)
              OutlinedButton.icon(
                onPressed: onOpenPathFinder,
                icon: const Icon(Icons.route_outlined, size: 16),
                label: const Text('人脉寻径'),
              ),
            OutlinedButton.icon(
              onPressed: onOpenExport,
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('导出图像'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilterSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
  ) {
    final filter = session.filter;
    final relationTypes =
        doc.allEdges.map((e) => e.relationType).toSet().toList()..sort();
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

  Widget _buildSingleNodeSection(
    BuildContext context,
    GraphDocument doc,
    int characterId,
  ) {
    final node = doc.nodes[characterId];
    final char = doc.allCharacters
        .where((c) => c.id == characterId)
        .firstOrNull;
    if (node == null && char == null) {
      return const Text('未找到人物数据');
    }

    final name = char?.name ?? node!.name;
    final gender = char?.gender ?? node!.gender;
    final avatarPath = char?.avatarPath ?? node?.avatarPath;
    final charMap = {for (final c in doc.allCharacters) c.id: c.name};
    final relatedEdges = doc.allEdges
        .where(
          (e) =>
              e.fromCharacterId == characterId ||
              e.toCharacterId == characterId,
        )
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OcAvatar(
              avatarPath: avatarPath,
              name: name,
              gender: gender,
              size: 48,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (gender.isNotEmpty)
                    Text(
                      '性别：$gender',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (node != null)
                    Text(
                      '坐标：(${node.position.dx.round()}, ${node.position.dy.round()})',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          onPressed: () => onOpenCharacterProfile(characterId),
          icon: const Icon(Icons.badge_outlined, size: 18),
          label: const Text('打开完整人物档案'),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            OutlinedButton.icon(
              onPressed: () => onLocateCharacter(characterId),
              icon: const Icon(Icons.my_location, size: 16),
              label: const Text('定位居中'),
            ),
            if (!doc.isWorldLocked) ...[
              OutlinedButton.icon(
                onPressed: () => onStartConnectFromNode(characterId),
                icon: const Icon(Icons.timeline, size: 16),
                label: const Text('以此连线'),
              ),
              OutlinedButton.icon(
                onPressed: onRemoveSelectedNodes,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                ),
                icon: const Icon(Icons.layers_clear_outlined, size: 16),
                label: const Text('移出画布'),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '关联关系 (${relatedEdges.length})',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (relatedEdges.isEmpty)
          Text('暂无人物关系', style: Theme.of(context).textTheme.bodySmall)
        else
          for (final edge in relatedEdges)
            Card(
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: ListTile(
                dense: true,
                title: Text(
                  edge.fromCharacterId == characterId
                      ? '${edge.isBidirectional ? "↔" : "→"} ${charMap[edge.toCharacterId] ?? "#${edge.toCharacterId}"}'
                      : '${edge.isBidirectional ? "↔" : "←"} ${charMap[edge.fromCharacterId] ?? "#${edge.fromCharacterId}"}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  edge.relationType +
                      (edge.note != null && edge.note!.isNotEmpty
                          ? ' · ${edge.note}'
                          : ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right, size: 16),
                onTap: () => onSelectEdge(edge.relationId),
              ),
            ),
      ],
    );
  }

  Widget _buildEdgeSection(
    BuildContext context,
    GraphDocument doc,
    Set<int> selectedEdgeIds,
    bool isDark,
  ) {
    final selected = doc.allEdges
        .where((e) => selectedEdgeIds.contains(e.relationId))
        .toList(growable: false);
    if (selected.isEmpty) return const SizedBox.shrink();

    final charMap = {for (final c in doc.allCharacters) c.id: c.name};
    if (selected.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '共选中 ${selected.length} 条关系',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          if (!doc.isWorldLocked)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: onDeleteSelectedEdges,
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('删除所选关系'),
            ),
        ],
      );
    }

    final edge = selected.first;
    final fromName =
        charMap[edge.fromCharacterId] ?? '#${edge.fromCharacterId}';
    final toName = charMap[edge.toCharacterId] ?? '#${edge.toCharacterId}';
    final relColor = RelationStyleHelper.getRelationColor(
      edge.relationType,
      isBidirectional: edge.isBidirectional,
      isDark: isDark,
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
                '$fromName ${edge.isBidirectional ? "↔" : "→"} $toName',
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
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final type in defaultRelationTypes)
                ChoiceChip(
                  label: Text(type, style: const TextStyle(fontSize: 12)),
                  selected: edge.relationType == type,
                  onSelected: (_) {
                    if (edge.relationType != type) {
                      onUpdateRelation(edge, edge.copyWith(relationType: type));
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

  Widget _buildFamilyGroupSection(
    BuildContext context,
    GraphDocument doc,
    Set<int> selectedEdgeIds,
  ) {
    final members = doc.allEdges
        .where((e) => selectedEdgeIds.contains(e.relationId))
        .toList(growable: false);
    final charMap = {for (final c in doc.allCharacters) c.id: c.name};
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
              '${charMap[edge.fromCharacterId] ?? "#"} → ${charMap[edge.toCharacterId] ?? "#"}',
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

  Widget _buildMultiNodeSection(
    BuildContext context,
    GraphDocument doc,
    Set<int> selectedNodeIds,
  ) {
    final canDistribute = selectedNodeIds.length >= 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '已选中 ${selectedNodeIds.length} 个人物节点',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.tonalIcon(
          onPressed: onFitSelection,
          icon: const Icon(Icons.center_focus_strong, size: 18),
          label: const Text('适应选中节点'),
        ),
        if (!doc.isWorldLocked) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            '对齐与分布',
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final mode in NodeAlignMode.values)
                Tooltip(
                  message: mode.label,
                  child: ActionChip(
                    avatar: Icon(mode.icon, size: 16),
                    label: Text(
                      mode.label,
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed:
                        (mode == NodeAlignMode.distributeH ||
                                mode == NodeAlignMode.distributeV) &&
                            !canDistribute
                        ? null
                        : () => onAlignNodes(mode),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: onRemoveSelectedNodes,
            icon: const Icon(Icons.layers_clear_outlined, size: 18),
            label: const Text('批量移出画布'),
          ),
        ],
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final String value;

  const _MetricChip({required this.label, required this.value});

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
