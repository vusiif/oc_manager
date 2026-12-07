import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/design_tokens.dart';
import '../../relation/relation_graph_page.dart';
import '../application/graph_document_loader.dart';

/// Controlled read-only fallback preview of the legacy [RelationGraphPage]
/// mounted at `/world/:worldId/graph-legacy` for single-session comparison.
///
/// Editing interactions and keyboard shortcuts are locked via [AbsorbPointer]
/// and non-focusable [Focus]; warns explicitly when negative-coordinate nodes
/// created in Relation Studio 2.0 are present.
class LegacyGraphReadOnlyPage extends ConsumerWidget {
  final int worldId;

  const LegacyGraphReadOnlyPage({super.key, required this.worldId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docAsync = ref.watch(
      relationEditorDocumentProvider((worldId: worldId, canvasId: null)),
    );
    final negCount =
        docAsync.valueOrNull?.nodes.values
            .where((n) => n.position.dx < 0 || n.position.dy < 0)
            .length ??
        0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('旧版关系图（只读回退预览）'),
        actions: [
          TextButton.icon(
            onPressed: () {
              final router = GoRouter.maybeOf(context);
              if (router != null) {
                router.pushReplacement('/world/$worldId/graph');
              } else {
                Navigator.maybePop(context);
              }
            },
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('前往新版工作台'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.14),
              border: Border(
                bottom: BorderSide(
                  color: AppColors.warning.withValues(alpha: 0.45),
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: AppColors.warning,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前为旧版只读回退预览，所有编辑交互已锁定。请前往新版关系工作台进行编辑。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (negCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '检测到 $negCount 个负坐标节点，旧版视口偏移可能与新版不一致。',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppColors.warning),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Focus(
              canRequestFocus: false,
              descendantsAreFocusable: false,
              child: AbsorbPointer(
                absorbing: true,
                child: RelationGraphPage(worldId: worldId),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
