import 'package:flutter/material.dart';

import '../domain/editor_state.dart';
import '../interaction/interaction_controller.dart';
import '../rendering/relation_canvas_painter.dart';

/// Isolated pure-Canvas interaction surface for Relation Studio 2.0.
///
/// Forwards all pointer/wheel events to [interactionController] and repaints
/// solely via [renderNotifier] with zero Widget tree rebuilds during pan,
/// pinch-zoom, node dragging, or marquee box selection.
class RelationCanvasSurface extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final InteractionController interactionController;
  final VoidCallback? onWidgetBuild;
  final VoidCallback? onCanvasPaint;

  const RelationCanvasSurface({
    super.key,
    required this.renderNotifier,
    required this.interactionController,
    this.onWidgetBuild,
    this.onCanvasPaint,
  });

  @override
  Widget build(BuildContext context) {
    onWidgetBuild?.call();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: interactionController.onPointerDown,
      onPointerMove: interactionController.onPointerMove,
      onPointerUp: interactionController.onPointerUp,
      onPointerCancel: interactionController.onPointerCancel,
      onPointerSignal: interactionController.onPointerSignal,
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        onHover: interactionController.onPointerHover,
        onExit: (_) => interactionController.onPointerExit(),
        child: ClipRect(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: RelationCanvasPainter(
                renderListenable: renderNotifier,
                isDark: isDark,
                onPaint: onCanvasPaint,
              ),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}
