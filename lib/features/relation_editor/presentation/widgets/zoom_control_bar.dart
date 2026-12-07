import 'package:flutter/material.dart';

import '../../../../core/design/design_tokens.dart';
import '../../domain/editor_state.dart';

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
    final bgColor = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: 0.94);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return ValueListenableBuilder<CanvasRenderState>(
      valueListenable: renderNotifier,
      builder: (context, state, _) {
        final doc = state.document;
        final percent = (state.viewport.scale * 100).round();
        final selectedNodes = state.session.selectedNodeIds.length;
        final selectedEdges = state.session.selectedEdgeIds.length;
        final selectionSuffix = selectedNodes > 0
            ? ' · 已选 $selectedNodes 人物'
            : (selectedEdges > 0 ? ' · 已选 $selectedEdges 条关系' : '');

        return Material(
          elevation: 3,
          borderRadius: AppRadius.radiusFull,
          color: bgColor,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusFull,
              border: Border.all(color: borderColor),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showStats = constraints.maxWidth >= 260;
                final buttons = <Widget>[
                  IconButton(
                    tooltip: '缩小',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onZoomOut,
                    icon: const Icon(Icons.remove, size: 17),
                  ),
                  Tooltip(
                    message: '重置缩放到 100%',
                    child: InkWell(
                      borderRadius: AppRadius.radiusSm,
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
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '放大',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onZoomIn,
                    icon: const Icon(Icons.add, size: 17),
                  ),
                  IconButton(
                    tooltip: '适应全部节点',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: onFitAll,
                    icon: const Icon(Icons.fit_screen_outlined, size: 17),
                  ),
                  if (selectedNodes > 0)
                    IconButton(
                      tooltip: '适应选中节点',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: onFitSelection,
                      icon: const Icon(Icons.center_focus_strong, size: 17),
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
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: Text(
                          '${doc.nodes.length} 人物 · ${doc.placedEdges.length} 关系 · ${doc.allCharacters.length} 世界总角色$selectionSuffix',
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
