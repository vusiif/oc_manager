import 'package:material_ui/material_ui.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';
import 'selective_render_builder.dart';

/// Floating bottom-left zoom controls & document status pill.
class ZoomControlBar extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onResetZoom;
  final VoidCallback onFitAll;
  final VoidCallback onFitSelection;

  const ZoomControlBar({
    super.key,
    required this.renderNotifier,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
    required this.onFitAll,
    required this.onFitSelection,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = AppColors.surfaceElevated(isDark).withValues(alpha: 0.96);
    final borderColor = AppColors.borderStrong(isDark);

    return SelectiveRenderBuilder<
      ({
        int percent,
        int nodeCount,
        int edgeCount,
        int totalChars,
        int selectedNodes,
        int selectedEdges,
      })
    >(
      renderListenable: renderNotifier,
      selector: (state) => (
        percent: (state.viewport.scale * 100).round(),
        nodeCount: state.document.nodes.length,
        edgeCount: state.document.placedEdges.length,
        totalChars: state.document.allCharacters.length,
        selectedNodes: state.session.selectedNodeIds.length,
        selectedEdges: state.session.selectedEdgeIds.length,
      ),
      builder: (context, slice, _) {
        final percent = slice.percent;
        final selectedNodes = slice.selectedNodes;
        final selectedEdges = slice.selectedEdges;
        final selectionSuffix = selectedNodes > 0
            ? ' · 已选 $selectedNodes 人物'
            : (selectedEdges > 0 ? ' · 已选 $selectedEdges 条关系' : '');

        return Material(
          elevation: 0,
          borderRadius: AppRadius.radiusMd,
          color: bgColor,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: borderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showStats = constraints.maxWidth >= 260;
                final buttons = <Widget>[
                  IconButton(
                    tooltip: '缩小',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onZoomOut,
                    icon: const Icon(Icons.remove, size: 16),
                  ),
                  Tooltip(
                    message: '重置缩放到 100%',
                    child: InkWell(
                      borderRadius: AppRadius.radiusXs,
                      onTap: onResetZoom,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Semantics(
                          label: '当前缩放比例 $percent%',
                          child: Text(
                            '$percent%',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '放大',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onZoomIn,
                    icon: const Icon(Icons.add, size: 16),
                  ),
                  IconButton(
                    tooltip: '适应全部节点',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onFitAll,
                    icon: const Icon(Icons.fit_screen_outlined, size: 16),
                  ),
                  if (selectedNodes > 0)
                    IconButton(
                      tooltip: '适应选中节点',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: onFitSelection,
                      icon: const Icon(Icons.center_focus_strong, size: 16),
                    ),
                ];

                if (!showStats) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: buttons,
                    ),
                  );
                }

                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...buttons,
                    Container(
                      width: 1,
                      height: 16,
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs + 2,
                      ),
                      color: AppColors.border(isDark),
                    ),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: Text(
                          '${slice.nodeCount} 人物 · ${slice.edgeCount} 关系 · ${slice.totalChars} 世界总角色$selectionSuffix',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
