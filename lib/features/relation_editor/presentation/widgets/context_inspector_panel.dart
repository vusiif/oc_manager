import 'package:flutter/material.dart';

import '../../../../core/design/components/oc_avatar.dart';
import '../../../../core/design/design_tokens.dart';
import '../../analysis/pedigree_alias_planner.dart';
import '../../analysis/pedigree_analyzer.dart';
import '../../rendering/relation_style_helper.dart';
import '../../domain/pedigree_gender_rules.dart';
import '../../domain/relation_constants.dart'
    show
        NodeAlignMode,
        defaultRelationTypes,
        familyRelationTypes,
        genderbendRelationTypes,
        spouseRelationTypes;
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
  final VoidCallback? onAutoFamilyLayout;
  final VoidCallback onOpenPathFinder;
  final VoidCallback onOpenExport;
  final VoidCallback? onSwitchWorkspace;
  final ValueChanged<int>? onQuickAddParents;
  final ValueChanged<int>? onQuickAddSpouse;
  final ValueChanged<int>? onQuickAddChildren;
  final ValueChanged<int>? onCreateGenderbendForm;
  final ValueChanged<int>? onQuickAddSelfLoop;
  final ValueChanged<bool>? onTogglePedigreeAliases;
  final ValueChanged<int>? onToggleForcedAlias;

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
    this.onAutoFamilyLayout,
    required this.onOpenPathFinder,
    required this.onOpenExport,
    this.onSwitchWorkspace,
    this.onQuickAddParents,
    this.onQuickAddSpouse,
    this.onQuickAddChildren,
    this.onCreateGenderbendForm,
    this.onQuickAddSelfLoop,
    this.onTogglePedigreeAliases,
    this.onToggleForcedAlias,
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
                          session,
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
    final isFamilyMode = doc.workspaceMode == GraphWorkspaceMode.family;
    if (isFamilyMode) {
      return _buildFamilyOverviewSection(context, doc, session);
    }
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
          '${doc.workspaceMode.workspaceTitle} · 画布：${doc.canvasName}${doc.isWorldLocked ? "（只读锁定）" : ""}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: _MetricChip(label: '已放置', value: '${doc.nodes.length}'),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MetricChip(
                label: '总人物',
                value: '${doc.allCharacters.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MetricChip(
                label: '可见关系',
                value: '${doc.placedEdges.length}',
              ),
            ),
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
          alignment: WrapAlignment.center,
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
        if (isFamilyMode &&
            !doc.isWorldLocked &&
            doc.nodes.length >= 2 &&
            onAutoFamilyLayout != null) ...[
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
            onPressed: onAutoFamilyLayout,
            icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
            label: const Text('一键代际整理'),
          ),
        ],
        if (isFamilyMode &&
            !doc.isWorldLocked &&
            doc.allCharacters.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onOpenFamilyDialog,
            icon: const Icon(Icons.account_tree_outlined, size: 18),
            label: const Text('添加家谱亲子关系'),
          ),
        ] else if (!isFamilyMode && onSwitchWorkspace != null) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onSwitchWorkspace,
            icon: const Icon(Icons.account_tree_outlined, size: 18),
            label: const Text('前往家族谱系图'),
          ),
        ],
        if (isFamilyMode && doc.nodes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          _buildPedigreeDiagnosticsSection(context, doc, session),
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
        _buildBalancedButtons([
          if (!isFamilyMode && !doc.isWorldLocked && doc.nodes.length >= 2)
            OutlinedButton.icon(
              onPressed: onOpenAutoLayout,
              icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 16),
              label: const Text('自动布局'),
            ),
          if (!isFamilyMode && doc.allCharacters.length >= 2)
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
        ]),
      ],
    );
  }

  Widget _buildFamilyOverviewSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
  ) {
    final analysis = doc.nodes.isNotEmpty
        ? PedigreeAnalyzer.analyze(
            characterIds: doc.nodes.keys,
            edges: doc.placedEdges,
          )
        : null;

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
          '${doc.workspaceMode.workspaceTitle} · 画布：${doc.canvasName}${doc.isWorldLocked ? "（只读锁定）" : ""}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: _MetricChip(label: '已放置', value: '${doc.nodes.length}'),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MetricChip(
                label: '总人物',
                value: '${doc.allCharacters.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MetricChip(
                label: '可见关系',
                value: '${doc.placedEdges.length}',
              ),
            ),
          ],
        ),
        if (analysis != null && analysis.undirectedParentChildCount > 0) ...[
          const SizedBox(height: AppSpacing.md),
          InkWell(
            borderRadius: AppRadius.radiusMd,
            onTap: () =>
                onSelectEdge(analysis.undirectedParentChildEdgeIds.first),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.14),
                borderRadius: AppRadius.radiusMd,
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      '有 ${analysis.undirectedParentChildCount} 条亲子关系未分长幼，点击快速指定谁是父母',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 16),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (!doc.isWorldLocked &&
            doc.nodes.length >= 2 &&
            onAutoFamilyLayout != null) ...[
          FilledButton.icon(
            onPressed: onAutoFamilyLayout,
            icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
            label: const Text('一键整理谱系'),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _buildBalancedButtons([
          FilledButton.tonalIcon(
            onPressed: onFitAll,
            icon: const Icon(Icons.fit_screen_outlined, size: 16),
            label: const Text('适应全部节点'),
          ),
          if (!doc.isWorldLocked && doc.allCharacters.isNotEmpty)
            OutlinedButton.icon(
              onPressed: onOpenFamilyDialog,
              icon: const Icon(Icons.account_tree_outlined, size: 16),
              label: const Text('快捷建立家庭'),
            ),
          OutlinedButton.icon(
            onPressed: onOpenExport,
            icon: const Icon(Icons.download_outlined, size: 16),
            label: const Text('导出图像'),
          ),
        ]),
        const SizedBox(height: AppSpacing.md),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
          title: Text(
            '显示与图例',
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '节点显示模式',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final mode in EditorNodeViewMode.values)
                  ChoiceChip(
                    label: Text(
                      mode.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: session.nodeViewMode == mode,
                    onSelected: (_) => onChangeViewMode(mode),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                const _LegendItem(
                  symbol: '□',
                  label: '男',
                  color: AppColors.genderMale,
                ),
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
                _LegendItem(symbol: '◌①', label: '分身', color: AppColors.brand),
                const _LegendItem(
                  symbol: '—',
                  label: '配偶',
                  color: Color(0xFFF43F5E),
                ),
                const _LegendItem(
                  symbol: '=',
                  label: '近亲',
                  color: Color(0xFFF43F5E),
                ),
                const _LegendItem(
                  symbol: '↓',
                  label: '亲子',
                  color: Color(0xFFF59E0B),
                ),
                const _LegendItem(
                  symbol: '╌',
                  label: '跨代',
                  color: Color(0xFFC026D3),
                ),
                const _LegendItem(
                  symbol: '⚥',
                  label: '性转',
                  color: Color(0xFF0891B2),
                ),
                _LegendItem(symbol: '↻', label: '自环', color: AppColors.warning),
              ],
            ),
          ],
        ),
        if (doc.nodes.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
            title: Text(
              '高级排布与诊断',
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            children: [_buildPedigreeDiagnosticsSection(context, doc, session)],
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
          title: Text(
            '筛选视图',
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          children: [_buildFilterSection(context, doc, session)],
        ),
      ],
    );
  }

  Widget _buildPedigreeDiagnosticsSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final analysis = PedigreeAnalyzer.analyze(
      characterIds: doc.nodes.keys,
      edges: doc.placedEdges,
    );
    final aliasPlan = session.enablePedigreeAliases
        ? PedigreeAliasPlanner.plan(
            characterIds: doc.nodes.keys,
            edges: doc.placedEdges,
            analysis: analysis,
            forcedAliasCharacterIds: session.forcedAliasCharacterIds,
          )
        : PedigreeAliasPlan.empty;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final rose = isDark ? const Color(0xFFFB7185) : const Color(0xFFF43F5E);
    final gold = isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);
    final crossGen = isDark ? const Color(0xFFE879F9) : const Color(0xFFC026D3);
    final teal = isDark ? const Color(0xFF22D3EE) : const Color(0xFF0891B2);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: AppRadius.radiusMd,
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '谱系结构诊断',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '共 ${analysis.generationCount} 代',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.brand,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          if (!analysis.hasComplexPedigree && analysis.genderbendEdgeCount == 0)
            Row(
              children: [
                const Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: AppColors.success,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    '标准树状谱系（无近亲/跨代交叉）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (analysis.sameGenConsanguineousCount > 0)
                  _DiagnosticBadge(
                    label: '同代近亲 ×${analysis.sameGenConsanguineousCount}',
                    color: rose,
                  ),
                if (analysis.crossGenerationCount > 0)
                  _DiagnosticBadge(
                    label: '跨代结合 ×${analysis.crossGenerationCount}',
                    color: crossGen,
                  ),
                if (analysis.genderbendEdgeCount > 0)
                  _DiagnosticBadge(
                    label: '性转同源 ×${analysis.genderbendEdgeCount}',
                    color: teal,
                    onTap: () => onSelectEdge(analysis.genderbendEdgeIds.first),
                  ),
                if (analysis.genderbendSelfUnionCount > 0)
                  _DiagnosticBadge(
                    label: '性转自交 ×${analysis.genderbendSelfUnionCount}',
                    color: rose,
                  ),
                if (analysis.selfLoopCount > 0)
                  _DiagnosticBadge(
                    label: '自繁衍自环 ×${analysis.selfLoopCount}',
                    color: AppColors.warning,
                    onTap: () => onSelectEdge(analysis.selfLoopEdgeIds.first),
                  ),
                if (analysis.cyclicEdgeCount > analysis.selfLoopCount)
                  _DiagnosticBadge(
                    label:
                        '血缘回环 ×${analysis.cyclicEdgeCount - analysis.selfLoopCount}',
                    color: AppColors.danger,
                    onTap: () => onSelectEdge(
                      analysis.cyclicEdgeIds
                          .difference(analysis.selfLoopEdgeIds)
                          .first,
                    ),
                  ),
                if (analysis.undirectedParentChildCount > 0)
                  _DiagnosticBadge(
                    label: '未定向亲子 ×${analysis.undirectedParentChildCount}',
                    color: AppColors.warning,
                    onTap: () => onSelectEdge(
                      analysis.undirectedParentChildEdgeIds.first,
                    ),
                  ),
              ],
            ),
          if (onTogglePedigreeAliases != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Divider(height: 1, color: borderColor),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '关键人物分身简图',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (session.enablePedigreeAliases)
                        Text(
                          aliasPlan.aliasCount > 0
                              ? '已拆分 ${aliasPlan.duplicatedCharacterCount} 位关键人物 · ${aliasPlan.aliasCount} 个分身'
                              : '当前谱系无需拆出分身',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: session.enablePedigreeAliases,
                  onChanged: onTogglePedigreeAliases,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              const _LegendItem(
                symbol: '□',
                label: '男',
                color: AppColors.genderMale,
              ),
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
              _LegendItem(symbol: '◌①', label: '分身', color: AppColors.brand),
              _LegendItem(symbol: '—', label: '配偶', color: rose),
              _LegendItem(symbol: '=', label: '近亲', color: rose),
              _LegendItem(symbol: '↓', label: '亲子', color: gold),
              _LegendItem(symbol: '╌', label: '跨代', color: crossGen),
              _LegendItem(symbol: '⚥', label: '性转', color: teal),
              _LegendItem(symbol: '↻', label: '自环', color: AppColors.warning),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
  ) {
    final filter = session.filter;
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

  Widget _buildSingleNodeSection(
    BuildContext context,
    GraphDocument doc,
    EditorSessionState session,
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
    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final relatedEdges = doc.workspaceEdges
        .where(
          (e) =>
              e.fromCharacterId == characterId ||
              e.toCharacterId == characterId,
        )
        .toList(growable: false);
    final genderbendPeerIds = <int>{
      for (final edge in relatedEdges)
        if (edge.isGenderbendEdge)
          if (edge.fromCharacterId == characterId &&
              edge.toCharacterId != characterId)
            edge.toCharacterId
          else if (edge.toCharacterId == characterId &&
              edge.fromCharacterId != characterId)
            edge.fromCharacterId,
    }.toList()..sort();
    final isFamilyMode = doc.workspaceMode == GraphWorkspaceMode.family;

    int aliasCountForChar = 0;
    int? dupNumForChar;
    if (isFamilyMode && session.enablePedigreeAliases && doc.nodes.isNotEmpty) {
      final analysis = PedigreeAnalyzer.analyze(
        characterIds: doc.nodes.keys,
        edges: doc.placedEdges,
      );
      final aliasPlan = PedigreeAliasPlanner.plan(
        characterIds: doc.nodes.keys,
        edges: doc.placedEdges,
        analysis: analysis,
        forcedAliasCharacterIds: session.forcedAliasCharacterIds,
      );
      aliasCountForChar = aliasPlan.aliases
          .where((a) => a.characterId == characterId)
          .length;
      dupNumForChar = aliasPlan.duplicateGroupNumbers[characterId];
    }
    final isForcedAlias = session.forcedAliasCharacterIds.contains(characterId);
    if (isFamilyMode) {
      return _buildFamilySingleNodeSection(
        context: context,
        doc: doc,
        session: session,
        characterId: characterId,
        name: name,
        gender: gender,
        avatarPath: avatarPath,
        charMap: charMap,
        relatedEdges: relatedEdges,
        genderbendPeerIds: genderbendPeerIds,
        aliasCountForChar: aliasCountForChar,
        dupNumForChar: dupNumForChar,
        isForcedAlias: isForcedAlias,
      );
    }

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
                  if (dupNumForChar != null && aliasCountForChar > 0)
                    Text(
                      '当前图中共有 ${1 + aliasCountForChar} 处节点 · 编号 ${PedigreeAliasPlanner.formatCircledNumber(dupNumForChar)}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.brand,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (genderbendPeerIds.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final peerId in genderbendPeerIds)
                ActionChip(
                  avatar: const Icon(Icons.transgender, size: 15),
                  label: Text(
                    '同源性转：${charMap[peerId] ?? '#$peerId'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => onLocateCharacter(peerId),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (isFamilyMode &&
            !doc.isWorldLocked &&
            PedigreeGenderRules.isAmbiguousDualGenderText(gender) &&
            onCreateGenderbendForm != null) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.xs),
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: AppRadius.radiusSm,
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: AppColors.warning,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    '检测到双性别描述「$gender」，建议拆分为不同性别的独立节点以精确连接谱系。',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
        FilledButton.icon(
          onPressed: () => onOpenCharacterProfile(characterId),
          icon: const Icon(Icons.badge_outlined, size: 18),
          label: const Text('打开完整人物档案'),
        ),
        const SizedBox(height: AppSpacing.sm),
        _buildBalancedButtons([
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
        ]),
        if (isFamilyMode &&
            !doc.isWorldLocked &&
            (onQuickAddParents != null ||
                onQuickAddSpouse != null ||
                onQuickAddChildren != null ||
                onCreateGenderbendForm != null ||
                onQuickAddSelfLoop != null)) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            '谱系快捷操作',
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          _buildBalancedButtons([
            if (onQuickAddParents != null && doc.allCharacters.length >= 2)
              OutlinedButton.icon(
                onPressed: () => onQuickAddParents!(characterId),
                icon: const Icon(Icons.north, size: 16),
                label: const Text('添加父母'),
              ),
            if (onQuickAddSpouse != null && doc.allCharacters.length >= 2)
              OutlinedButton.icon(
                onPressed: () => onQuickAddSpouse!(characterId),
                icon: const Icon(Icons.favorite_border, size: 16),
                label: const Text('添加配偶'),
              ),
            if (onQuickAddChildren != null && doc.allCharacters.length >= 2)
              OutlinedButton.icon(
                onPressed: () => onQuickAddChildren!(characterId),
                icon: const Icon(Icons.south, size: 16),
                label: const Text('添加子女'),
              ),
            if (onCreateGenderbendForm != null)
              OutlinedButton.icon(
                onPressed: () => onCreateGenderbendForm!(characterId),
                icon: const Icon(Icons.transgender, size: 16),
                label: const Text('生成性转形态'),
              ),
            if (onQuickAddSelfLoop != null)
              OutlinedButton.icon(
                onPressed: () => onQuickAddSelfLoop!(characterId),
                icon: const Icon(Icons.loop, size: 16),
                label: const Text('添加自回环'),
              ),
            if (onToggleForcedAlias != null &&
                (relatedEdges.length >= 2 || isForcedAlias))
              OutlinedButton.icon(
                onPressed: () => onToggleForcedAlias!(characterId),
                icon: Icon(
                  isForcedAlias
                      ? Icons.call_merge_outlined
                      : Icons.call_split_outlined,
                  size: 16,
                ),
                label: Text(isForcedAlias ? '取消强制分身' : '拆出分身简化连线'),
              ),
          ]),
        ],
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
            _buildRelatedEdgeTile(
              edge: edge,
              characterId: characterId,
              charMap: charMap,
            ),
      ],
    );
  }

  Widget _buildFamilySingleNodeSection({
    required BuildContext context,
    required GraphDocument doc,
    required EditorSessionState session,
    required int characterId,
    required String name,
    required String gender,
    required String? avatarPath,
    required Map<int, String> charMap,
    required List<GraphEdgeData> relatedEdges,
    required List<int> genderbendPeerIds,
    required int aliasCountForChar,
    required int? dupNumForChar,
    required bool isForcedAlias,
  }) {
    final charById = {for (final c in doc.allCharacters) c.id: c};
    final parentEdges = <GraphEdgeData>[];
    final spouseEdges = <GraphEdgeData>[];
    final childEdges = <GraphEdgeData>[];
    final undirectedParentChild = <GraphEdgeData>[];
    final otherSpecialEdges = <GraphEdgeData>[];

    for (final edge in relatedEdges) {
      if (edge.fromCharacterId == edge.toCharacterId) {
        otherSpecialEdges.add(edge);
      } else if (edge.isSpouseEdge) {
        spouseEdges.add(edge);
      } else if (edge.isParentChildEdge) {
        if (edge.isBidirectional) {
          undirectedParentChild.add(edge);
        } else if (edge.toCharacterId == characterId) {
          parentEdges.add(edge);
        } else {
          childEdges.add(edge);
        }
      } else {
        otherSpecialEdges.add(edge);
      }
    }

    String labelForOther(GraphEdgeData edge, {required int otherId}) {
      final other = charById[otherId];
      final sym = PedigreeGenderRules.shapeSymbol(other?.gender ?? '');
      final baseName = charMap[otherId] ?? '#$otherId';
      return '$sym $baseName';
    }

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
                  if (dupNumForChar != null && aliasCountForChar > 0)
                    Text(
                      '当前图中共有 ${1 + aliasCountForChar} 处节点 · 编号 ${PedigreeAliasPlanner.formatCircledNumber(dupNumForChar)}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.brand,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _buildBalancedButtons([
          FilledButton.tonalIcon(
            onPressed: () => onOpenCharacterProfile(characterId),
            icon: const Icon(Icons.badge_outlined, size: 16),
            label: const Text('完整档案'),
          ),
          OutlinedButton.icon(
            onPressed: () => onLocateCharacter(characterId),
            icon: const Icon(Icons.my_location, size: 16),
            label: const Text('居中'),
          ),
          if (!doc.isWorldLocked)
            OutlinedButton.icon(
              onPressed: onRemoveSelectedNodes,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
              ),
              icon: const Icon(Icons.layers_clear_outlined, size: 16),
              label: const Text('移出画布'),
            ),
        ]),
        if (undirectedParentChild.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            borderRadius: AppRadius.radiusMd,
            onTap: () => onSelectEdge(undirectedParentChild.first.relationId),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.14),
                borderRadius: AppRadius.radiusMd,
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      '有 ${undirectedParentChild.length} 条亲子未分长幼，点此快速确认',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 16),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _FamilyRoleCard(
          title: '父母',
          icon: Icons.north,
          emptyHint: '暂无父母记录',
          onAdd: (!doc.isWorldLocked && onQuickAddParents != null)
              ? () => onQuickAddParents!(characterId)
              : null,
          chips: [
            for (final e in parentEdges)
              ActionChip(
                label: Text(
                  '${labelForOther(e, otherId: e.fromCharacterId)}（${e.relationType}）',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _FamilyRoleCard(
          title: '配偶 / 伴侣',
          icon: Icons.favorite_border,
          emptyHint: '暂无配偶记录',
          onAdd: (!doc.isWorldLocked && onQuickAddSpouse != null)
              ? () => onQuickAddSpouse!(characterId)
              : null,
          chips: [
            for (final e in spouseEdges)
              ActionChip(
                label: Text(
                  labelForOther(
                    e,
                    otherId: e.fromCharacterId == characterId
                        ? e.toCharacterId
                        : e.fromCharacterId,
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _FamilyRoleCard(
          title: '子女',
          icon: Icons.south,
          emptyHint: '暂无子女记录',
          onAdd: (!doc.isWorldLocked && onQuickAddChildren != null)
              ? () => onQuickAddChildren!(characterId)
              : null,
          chips: [
            for (final e in childEdges)
              ActionChip(
                label: Text(
                  '${labelForOther(e, otherId: e.toCharacterId)}（${e.relationType}）',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => onSelectEdge(e.relationId),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
          title: Text(
            '特殊设定与高级',
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          children: [
            if (!doc.isWorldLocked &&
                PedigreeGenderRules.isAmbiguousDualGenderText(gender) &&
                onCreateGenderbendForm != null) ...[
              Container(
                padding: const EdgeInsets.all(AppSpacing.xs),
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: AppRadius.radiusSm,
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        '检测到双性别描述「$gender」，建议拆分为不同性别的独立节点以精确连接谱系。',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (genderbendPeerIds.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final peerId in genderbendPeerIds)
                    ActionChip(
                      avatar: const Icon(Icons.transgender, size: 15),
                      label: Text(
                        '同源性转：${charMap[peerId] ?? '#$peerId'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => onLocateCharacter(peerId),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (!doc.isWorldLocked)
              _buildBalancedButtons([
                if (onCreateGenderbendForm != null)
                  OutlinedButton.icon(
                    onPressed: () => onCreateGenderbendForm!(characterId),
                    icon: const Icon(Icons.transgender, size: 16),
                    label: const Text('生成性转形态'),
                  ),
                if (onQuickAddSelfLoop != null)
                  OutlinedButton.icon(
                    onPressed: () => onQuickAddSelfLoop!(characterId),
                    icon: const Icon(Icons.loop, size: 16),
                    label: const Text('添加自回环'),
                  ),
                if (onToggleForcedAlias != null &&
                    (relatedEdges.length >= 2 || isForcedAlias))
                  OutlinedButton.icon(
                    onPressed: () => onToggleForcedAlias!(characterId),
                    icon: Icon(
                      isForcedAlias
                          ? Icons.call_merge_outlined
                          : Icons.call_split_outlined,
                      size: 16,
                    ),
                    label: Text(isForcedAlias ? '取消强制分身' : '拆出分身简化连线'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => onStartConnectFromNode(characterId),
                  icon: const Icon(Icons.timeline, size: 16),
                  label: const Text('从此处手动拉线'),
                ),
              ]),
            if (otherSpecialEdges.isNotEmpty ||
                undirectedParentChild.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              for (final edge in [
                ...undirectedParentChild,
                ...otherSpecialEdges,
              ])
                _buildRelatedEdgeTile(
                  edge: edge,
                  characterId: characterId,
                  charMap: charMap,
                ),
            ],
          ],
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

    final charMap = PedigreeGenderRules.buildDisambiguatedNameMap(
      doc.allCharacters,
    );
    final charById = {for (final c in doc.allCharacters) c.id: c};
    final edge = selected.first;
    final fromChar = charById[edge.fromCharacterId];
    final toChar = charById[edge.toCharacterId];
    final fromGender = fromChar?.gender ?? '';
    final toGender = toChar?.gender ?? '';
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
        doc,
        edge,
        fromName,
        toName,
        fromGender,
        toGender,
        isSelfLoop,
        relColor,
      );
    }
    final quickTypes = doc.workspaceMode == GraphWorkspaceMode.family
        ? PedigreeGenderRules.allowedPedigreeRelationTypes(
            fromGender: fromGender,
            toGender: toGender,
            isSelfLoop: isSelfLoop,
          )
        : defaultRelationTypes;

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
              for (final type in quickTypes)
                ChoiceChip(
                  label: Text(type, style: const TextStyle(fontSize: 12)),
                  selected: edge.relationType == type,
                  onSelected: (_) {
                    if (edge.relationType != type) {
                      final isBi =
                          doc.workspaceMode == GraphWorkspaceMode.family
                          ? (spouseRelationTypes.contains(type) ||
                                genderbendRelationTypes.contains(type))
                          : edge.isBidirectional;
                      final shouldSwap =
                          doc.workspaceMode == GraphWorkspaceMode.family &&
                          !isSelfLoop &&
                          familyRelationTypes.contains(type) &&
                          PedigreeGenderRules.shouldSwapEndpointsForParentChild(
                            fromGender: fromGender,
                            toGender: toGender,
                            relationType: type,
                          );
                      onUpdateRelation(
                        edge,
                        edge.copyWith(
                          fromCharacterId: shouldSwap
                              ? edge.toCharacterId
                              : edge.fromCharacterId,
                          toCharacterId: shouldSwap
                              ? edge.fromCharacterId
                              : edge.toCharacterId,
                          relationType: type,
                          isBidirectional: familyRelationTypes.contains(type)
                              ? false
                              : isBi,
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
    BuildContext context,
    GraphDocument doc,
    GraphEdgeData edge,
    String fromName,
    String toName,
    String fromGender,
    String toGender,
    bool isSelfLoop,
    Color relColor,
  ) {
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

  Widget _buildFamilyGroupSection(
    BuildContext context,
    GraphDocument doc,
    Set<int> selectedEdgeIds,
  ) {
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
            alignment: WrapAlignment.center,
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

  Widget _buildBalancedButtons(List<Widget> buttons) {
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

  Widget _buildRelatedEdgeTile({
    required GraphEdgeData edge,
    required int characterId,
    required Map<int, String> charMap,
  }) {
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

class _DiagnosticBadge extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _DiagnosticBadge({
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

class _FamilyRoleCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String emptyHint;
  final List<Widget> chips;
  final VoidCallback? onAdd;

  const _FamilyRoleCard({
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
