import 'package:flutter/material.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../domain/editor_state.dart';
import '../interaction/interaction_controller.dart';
import '../rendering/avatar_image_cache.dart';
import '../rendering/relation_canvas_painter.dart';

/// Isolated pure-Canvas interaction surface for Relation Studio 2.0.
///
/// Forwards all pointer/wheel events to [interactionController], accepts
/// character drops from [CharacterLibraryPanel], and repaints solely via
/// [renderNotifier] + [avatarCache] with zero Widget tree rebuilds during pan,
/// pinch-zoom, node dragging, or marquee box selection.
class RelationCanvasSurface extends StatelessWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final InteractionController interactionController;
  final AvatarImageCache? avatarCache;
  final void Function(Character character, Offset worldPos)? onCharacterDropped;
  final VoidCallback? onWidgetBuild;
  final VoidCallback? onCanvasPaint;

  const RelationCanvasSurface({
    super.key,
    required this.renderNotifier,
    required this.interactionController,
    this.avatarCache,
    this.onCharacterDropped,
    this.onWidgetBuild,
    this.onCanvasPaint,
  });

  @override
  Widget build(BuildContext context) {
    onWidgetBuild?.call();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DragTarget<Character>(
      onWillAcceptWithDetails: (details) {
        final state = renderNotifier.value;
        return !state.document.isWorldLocked && !state.session.isReadOnly;
      },
      onAcceptWithDetails: (details) {
        final renderObj = context.findRenderObject();
        if (renderObj is! RenderBox) return;
        final localPos = renderObj.globalToLocal(details.offset);
        final worldPos = renderNotifier.value.viewport.screenToWorld(localPos);
        onCharacterDropped?.call(details.data, worldPos);
      },
      builder: (context, candidateData, _) {
        final isDragHovering = candidateData.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPressStart: (details) =>
              interactionController.handleLongPressAt(details.localPosition),
          child: Listener(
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
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: isDragHovering
                    ? BoxDecoration(
                        border: Border.all(color: AppColors.brand, width: 2.0),
                      )
                    : const BoxDecoration(),
                child: ClipRect(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: RelationCanvasPainter(
                        renderListenable: renderNotifier,
                        avatarCache: avatarCache,
                        isDark: isDark,
                        onPaint: onCanvasPaint,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
