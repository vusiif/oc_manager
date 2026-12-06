import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design_tokens.dart';
import '../application/graph_document_loader.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import '../domain/viewport_state.dart';
import 'relation_canvas_surface.dart';

/// Phase 0 isolated read-only Relation Studio 2.0 prototype page.
///
/// Mounted at `/world/:worldId/graph-v2` without modifying the legacy
/// `/world/:worldId/graph` editor.
class RelationEditorPage extends ConsumerStatefulWidget {
  final int worldId;
  final int? canvasId;
  final VoidCallback? onSurfaceBuild;
  final VoidCallback? onCanvasPaint;

  const RelationEditorPage({
    super.key,
    required this.worldId,
    this.canvasId,
    this.onSurfaceBuild,
    this.onCanvasPaint,
  });

  @override
  ConsumerState<RelationEditorPage> createState() => _RelationEditorPageState();
}

class _RelationEditorPageState extends ConsumerState<RelationEditorPage> {
  ValueNotifier<CanvasRenderState>? _renderNotifier;
  GraphDocument? _lastDocument;
  Size _viewportSize = Size.zero;

  @override
  void dispose() {
    _renderNotifier?.dispose();
    super.dispose();
  }

  ValueNotifier<CanvasRenderState> _ensureRenderNotifier(GraphDocument doc) {
    final existing = _renderNotifier;
    if (existing == null) {
      _lastDocument = doc;
      final initialState = CanvasRenderState(
        document: doc,
        viewport: doc.initialViewport,
        session: EditorSessionState(
          toolMode: EditorToolMode.pan,
          isReadOnly: true,
        ),
      );
      final notifier = ValueNotifier<CanvasRenderState>(initialState);
      _renderNotifier = notifier;
      return notifier;
    }

    if (!identical(_lastDocument, doc)) {
      final prevDoc = _lastDocument;
      _lastDocument = doc;
      final switchedTarget =
          prevDoc == null ||
          prevDoc.worldId != doc.worldId ||
          prevDoc.canvasId != doc.canvasId;
      final current = existing.value;
      existing.value = current.copyWith(
        document: doc,
        viewport: switchedTarget ? doc.initialViewport : current.viewport,
        session: current.session.copyWith(isReadOnly: true),
      );
    }
    return existing;
  }

  void _zoomBy(double factor) {
    final notifier = _renderNotifier;
    if (notifier == null) return;
    final anchor = _viewportSize.isEmpty
        ? Offset.zero
        : Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0);
    final current = notifier.value;
    notifier.value = current.copyWith(
      viewport: current.viewport.zoomAt(
        anchorScreen: anchor,
        nextScale: current.viewport.scale * factor,
      ),
    );
  }

  void _fitToContent() {
    final notifier = _renderNotifier;
    if (notifier == null) return;
    final current = notifier.value;
    final fitted = ViewportState.fitBounds(
      contentBounds: current.document.computeContentBounds(),
      viewportSize: _viewportSize,
    );
    notifier.value = current.copyWith(viewport: fitted);
  }

  @override
  Widget build(BuildContext context) {
    final target = (worldId: widget.worldId, canvasId: widget.canvasId);
    final docAsync = ref.watch(relationEditorDocumentProvider(target));

    return docAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('关系工作台 2.0（只读原型）')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: const Text('关系工作台 2.0（只读原型）')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 40,
                  color: AppColors.danger,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text('加载关系图谱失败：$err', textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: () =>
                      ref.invalidate(relationEditorDocumentProvider(target)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (doc) {
        final renderNotifier = _ensureRenderNotifier(doc);
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Scaffold(
          appBar: AppBar(
            titleSpacing: AppSpacing.sm,
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    '关系工作台 2.0 · ${doc.canvasName}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _StatusBadge(
                  icon: doc.isWorldLocked
                      ? Icons.lock_outline
                      : Icons.visibility_outlined,
                  label: doc.isWorldLocked ? '只读锁定' : '只读原型',
                  color: doc.isWorldLocked
                      ? AppColors.warning
                      : AppColors.brand,
                ),
              ],
            ),
            actions: [
              ValueListenableBuilder<CanvasRenderState>(
                valueListenable: renderNotifier,
                builder: (context, state, _) {
                  final percent = (state.viewport.scale * 100).round();
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '缩小',
                        onPressed: () => _zoomBy(1.0 / 1.2),
                        icon: const Icon(Icons.remove, size: 18),
                      ),
                      Semantics(
                        label: '当前缩放比例 $percent%',
                        child: Text(
                          '$percent%',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: '放大',
                        onPressed: () => _zoomBy(1.2),
                        icon: const Icon(Icons.add, size: 18),
                      ),
                      IconButton(
                        tooltip: '适应全部节点',
                        onPressed: _fitToContent,
                        icon: const Icon(Icons.fit_screen_outlined, size: 18),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              _viewportSize = constraints.biggest;
              return Stack(
                children: [
                  Positioned.fill(
                    child: RelationCanvasSurface(
                      renderNotifier: renderNotifier,
                      onWidgetBuild: widget.onSurfaceBuild,
                      onCanvasPaint: widget.onCanvasPaint,
                    ),
                  ),
                  if (doc.nodes.isEmpty)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurface
                              : AppColors.lightSurface,
                          borderRadius: AppRadius.radiusMd,
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder,
                          ),
                        ),
                        child: Text(
                          '当前画布暂无已放置角色（世界观共 ${doc.allCharacters.length} 名角色）',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  Positioned(
                    left: AppSpacing.md,
                    bottom: AppSpacing.md,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color:
                              (isDark
                                      ? AppColors.darkSurface
                                      : AppColors.lightSurface)
                                  .withValues(alpha: 0.92),
                          borderRadius: AppRadius.radiusFull,
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder,
                          ),
                        ),
                        child: Text(
                          '${doc.nodes.length} 人物 · ${doc.placedEdges.length} 关系 · ${doc.allCharacters.length} 世界总角色',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _StatusBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.radiusFull,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
