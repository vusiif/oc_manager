import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';
import '../../domain/graph_document.dart';
import '../../domain/relation_constants.dart' show NodeAlignMode;
import 'inspector/canvas_overview_inspector.dart';
import 'inspector/edge_inspector.dart';
import 'inspector/inspector_shared_widgets.dart';
import 'inspector/multi_node_inspector.dart';
import 'inspector/single_node_inspector.dart';
import 'selective_render_builder.dart';

/// Contextual right-side (desktop) / bottom-sheet (mobile) inspector panel
/// displaying canvas overview, single character, single relation, family group,
/// or multi-selection controls.
///
/// Uses [SelectiveRenderBuilder] so pan, zoom, drag, and hover transients do
/// not trigger rebuilds, and caches [PedigreeAnalyzer]/[PedigreeAliasPlanner]
/// results across selection changes via [PedigreeAnalysisCache].
class ContextInspectorPanel extends StatefulWidget {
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
  State<ContextInspectorPanel> createState() => _ContextInspectorPanelState();
}

class _ContextInspectorPanelState extends State<ContextInspectorPanel> {
  final PedigreeAnalysisCache _analysisCache = PedigreeAnalysisCache();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkSidebar : AppColors.lightSidebar;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Material(
      color: bgColor,
      child: Container(
        width: widget.isBottomSheet ? null : 300.0,
        decoration: BoxDecoration(
          border: widget.isBottomSheet
              ? null
              : Border(left: BorderSide(color: borderColor)),
        ),
        child: SelectiveRenderBuilder<_InspectorRenderSlice>(
          renderListenable: widget.renderNotifier,
          selector: (state) => _InspectorRenderSlice(
            doc: state.document,
            selectedNodeIds: state.session.selectedNodeIds,
            selectedEdgeIds: state.session.selectedEdgeIds,
            selectedFamilyGroupKey: state.session.selectedFamilyGroupKey,
            nodeViewMode: state.session.nodeViewMode,
            filter: state.session.filter,
            isReadOnly: state.session.isReadOnly,
            enablePedigreeAliases: state.session.enablePedigreeAliases,
            forcedAliasCharacterIds: state.session.forcedAliasCharacterIds,
            session: state.session,
          ),
          builder: (context, slice, _) {
            final doc = slice.doc;
            final session = slice.session;
            final selectedNodeIds = slice.selectedNodeIds;
            final selectedEdgeIds = slice.selectedEdgeIds;
            final isFamilyGroup = slice.selectedFamilyGroupKey != null;

            final String headerTitle;
            if (selectedNodeIds.length > 1) {
              headerTitle = '多选 (${selectedNodeIds.length} 人物)';
            } else if (selectedNodeIds.length == 1) {
              headerTitle = '人物属性';
            } else if (isFamilyGroup && selectedEdgeIds.isNotEmpty) {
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
                      if (widget.onClose != null)
                        IconButton(
                          tooltip: widget.isBottomSheet ? '关闭检查器' : '隐藏属性检查器',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onClose,
                          icon: Icon(
                            widget.isBottomSheet
                                ? Icons.close
                                : Icons.chevron_right,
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
                        MultiNodeInspector(
                          doc: doc,
                          selectedNodeIds: selectedNodeIds,
                          onFitSelection: widget.onFitSelection,
                          onAlignNodes: widget.onAlignNodes,
                          onRemoveSelectedNodes: widget.onRemoveSelectedNodes,
                        )
                      else if (selectedNodeIds.length == 1)
                        SingleNodeInspector(
                          doc: doc,
                          session: session,
                          characterId: selectedNodeIds.first,
                          analysisCache: _analysisCache,
                          onOpenCharacterProfile: widget.onOpenCharacterProfile,
                          onLocateCharacter: widget.onLocateCharacter,
                          onStartConnectFromNode: widget.onStartConnectFromNode,
                          onRemoveSelectedNodes: widget.onRemoveSelectedNodes,
                          onSelectEdge: widget.onSelectEdge,
                          onQuickAddParents: widget.onQuickAddParents,
                          onQuickAddSpouse: widget.onQuickAddSpouse,
                          onQuickAddChildren: widget.onQuickAddChildren,
                          onCreateGenderbendForm: widget.onCreateGenderbendForm,
                          onQuickAddSelfLoop: widget.onQuickAddSelfLoop,
                          onToggleForcedAlias: widget.onToggleForcedAlias,
                        )
                      else if (selectedEdgeIds.isNotEmpty)
                        EdgeInspector(
                          doc: doc,
                          selectedEdgeIds: selectedEdgeIds,
                          isFamilyGroupSelected: isFamilyGroup,
                          isDark: isDark,
                          onSelectEdge: widget.onSelectEdge,
                          onUpdateRelation: widget.onUpdateRelation,
                          onOpenEditRelationDialog:
                              widget.onOpenEditRelationDialog,
                          onDeleteSelectedEdges: widget.onDeleteSelectedEdges,
                        )
                      else
                        CanvasOverviewInspector(
                          doc: doc,
                          session: session,
                          analysisCache: _analysisCache,
                          onChangeViewMode: widget.onChangeViewMode,
                          onFitAll: widget.onFitAll,
                          onOpenFamilyDialog: widget.onOpenFamilyDialog,
                          onSelectEdge: widget.onSelectEdge,
                          onUpdateFilter: widget.onUpdateFilter,
                          onClearFilter: widget.onClearFilter,
                          onOpenAutoLayout: widget.onOpenAutoLayout,
                          onAutoFamilyLayout: widget.onAutoFamilyLayout,
                          onOpenPathFinder: widget.onOpenPathFinder,
                          onOpenExport: widget.onOpenExport,
                          onSwitchWorkspace: widget.onSwitchWorkspace,
                          onTogglePedigreeAliases:
                              widget.onTogglePedigreeAliases,
                        ),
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
}

class _InspectorRenderSlice {
  final GraphDocument doc;
  final Set<int> selectedNodeIds;
  final Set<int> selectedEdgeIds;
  final String? selectedFamilyGroupKey;
  final EditorNodeViewMode nodeViewMode;
  final EditorFilterState filter;
  final bool isReadOnly;
  final bool enablePedigreeAliases;
  final Set<int> forcedAliasCharacterIds;
  final EditorSessionState session;

  const _InspectorRenderSlice({
    required this.doc,
    required this.selectedNodeIds,
    required this.selectedEdgeIds,
    required this.selectedFamilyGroupKey,
    required this.nodeViewMode,
    required this.filter,
    required this.isReadOnly,
    required this.enablePedigreeAliases,
    required this.forcedAliasCharacterIds,
    required this.session,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _InspectorRenderSlice &&
        identical(other.doc, doc) &&
        setEquals(other.selectedNodeIds, selectedNodeIds) &&
        setEquals(other.selectedEdgeIds, selectedEdgeIds) &&
        other.selectedFamilyGroupKey == selectedFamilyGroupKey &&
        other.nodeViewMode == nodeViewMode &&
        other.filter == filter &&
        other.isReadOnly == isReadOnly &&
        other.enablePedigreeAliases == enablePedigreeAliases &&
        setEquals(other.forcedAliasCharacterIds, forcedAliasCharacterIds);
  }

  @override
  int get hashCode => Object.hash(
    identityHashCode(doc),
    Object.hashAllUnordered(selectedNodeIds),
    Object.hashAllUnordered(selectedEdgeIds),
    selectedFamilyGroupKey,
    nodeViewMode,
    filter,
    isReadOnly,
    enablePedigreeAliases,
    Object.hashAllUnordered(forcedAliasCharacterIds),
  );
}
