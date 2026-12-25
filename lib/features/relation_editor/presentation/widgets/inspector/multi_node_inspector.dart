import 'package:material_ui/material_ui.dart';

import '../../../../../core/design/design_tokens.dart';
import '../../../domain/graph_document.dart';
import '../../../domain/relation_constants.dart' show NodeAlignMode;

/// Multi-node selection inspector section with alignment, distribution, and
/// batch canvas removal controls.
class MultiNodeInspector extends StatelessWidget {
  final GraphDocument doc;
  final Set<int> selectedNodeIds;
  final VoidCallback onFitSelection;
  final ValueChanged<NodeAlignMode> onAlignNodes;
  final VoidCallback onRemoveSelectedNodes;

  const MultiNodeInspector({
    super.key,
    required this.doc,
    required this.selectedNodeIds,
    required this.onFitSelection,
    required this.onAlignNodes,
    required this.onRemoveSelectedNodes,
  });

  @override
  Widget build(BuildContext context) {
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
}
