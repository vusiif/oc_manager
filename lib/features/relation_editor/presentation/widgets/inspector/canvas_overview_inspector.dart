import 'package:material_ui/material_ui.dart';

import '../../../../../core/design/design_tokens.dart';
import '../../../domain/editor_state.dart';
import '../../../domain/graph_document.dart';
import 'inspector_shared_widgets.dart';

/// Canvas overview inspector section for both relation-network mode and
/// family-pedigree mode, backed by [PedigreeAnalysisCache].
class CanvasOverviewInspector extends StatelessWidget {
  final GraphDocument doc;
  final EditorSessionState session;
  final PedigreeAnalysisCache analysisCache;
  final ValueChanged<EditorNodeViewMode> onChangeViewMode;
  final VoidCallback onFitAll;
  final VoidCallback onOpenFamilyDialog;
  final ValueChanged<int> onSelectEdge;
  final ValueChanged<EditorFilterState> onUpdateFilter;
  final VoidCallback onClearFilter;
  final VoidCallback onOpenAutoLayout;
  final VoidCallback? onAutoFamilyLayout;
  final VoidCallback onOpenPathFinder;
  final VoidCallback onOpenExport;
  final VoidCallback? onSwitchWorkspace;
  final ValueChanged<bool>? onTogglePedigreeAliases;

  const CanvasOverviewInspector({
    super.key,
    required this.doc,
    required this.session,
    required this.analysisCache,
    required this.onChangeViewMode,
    required this.onFitAll,
    required this.onOpenFamilyDialog,
    required this.onSelectEdge,
    required this.onUpdateFilter,
    required this.onClearFilter,
    required this.onOpenAutoLayout,
    required this.onAutoFamilyLayout,
    required this.onOpenPathFinder,
    required this.onOpenExport,
    required this.onSwitchWorkspace,
    required this.onTogglePedigreeAliases,
  });

  @override
  Widget build(BuildContext context) {
    if (doc.workspaceMode == GraphWorkspaceMode.family) {
      return _buildFamilyOverview(context);
    }
    return _buildRelationOverview(context);
  }

  Widget _buildHeaderAndMetrics(BuildContext context) {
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
              child: InspectorMetricChip(
                label: '已放置',
                value: '${doc.nodes.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: InspectorMetricChip(
                label: '总人物',
                value: '${doc.allCharacters.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: InspectorMetricChip(
                label: '可见关系',
                value: '${doc.placedEdges.length}',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRelationOverview(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderAndMetrics(context),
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
        if (onSwitchWorkspace != null) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onSwitchWorkspace,
            icon: const Icon(Icons.account_tree_outlined, size: 18),
            label: const Text('前往家族谱系图'),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        InspectorFilterSection(
          doc: doc,
          filter: session.filter,
          onUpdateFilter: onUpdateFilter,
          onClearFilter: onClearFilter,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '智能排布与导出',
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        InspectorBalancedButtons(
          buttons: [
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

  Widget _buildFamilyOverview(BuildContext context) {
    final analysis = analysisCache.getAnalysis(doc);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderAndMetrics(context),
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
        InspectorBalancedButtons(
          buttons: [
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
          ],
        ),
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
            const PedigreeLegendWrap(),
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
            children: [_buildDiagnosticsCard(context)],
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
          children: [
            InspectorFilterSection(
              doc: doc,
              filter: session.filter,
              onUpdateFilter: onUpdateFilter,
              onClearFilter: onClearFilter,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDiagnosticsCard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final analysis = analysisCache.getAnalysis(doc)!;
    final aliasPlan = analysisCache.getAliasPlan(doc, session);

    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final rose = isDark ? const Color(0xFFFB7185) : const Color(0xFFF43F5E);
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
                  InspectorDiagnosticBadge(
                    label: '同代近亲 ×${analysis.sameGenConsanguineousCount}',
                    color: rose,
                  ),
                if (analysis.crossGenerationCount > 0)
                  InspectorDiagnosticBadge(
                    label: '跨代结合 ×${analysis.crossGenerationCount}',
                    color: crossGen,
                  ),
                if (analysis.genderbendEdgeCount > 0)
                  InspectorDiagnosticBadge(
                    label: '性转同源 ×${analysis.genderbendEdgeCount}',
                    color: teal,
                    onTap: () => onSelectEdge(analysis.genderbendEdgeIds.first),
                  ),
                if (analysis.genderbendSelfUnionCount > 0)
                  InspectorDiagnosticBadge(
                    label: '性转自交 ×${analysis.genderbendSelfUnionCount}',
                    color: rose,
                  ),
                if (analysis.selfLoopCount > 0)
                  InspectorDiagnosticBadge(
                    label: '自繁衍自环 ×${analysis.selfLoopCount}',
                    color: AppColors.warning,
                    onTap: () => onSelectEdge(analysis.selfLoopEdgeIds.first),
                  ),
                if (analysis.cyclicEdgeCount > analysis.selfLoopCount)
                  InspectorDiagnosticBadge(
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
                  InspectorDiagnosticBadge(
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
          const PedigreeLegendWrap(),
        ],
      ),
    );
  }
}
