import 'package:material_ui/material_ui.dart';

import '../../../core/design/design_tokens.dart';
import '../../../data/database/app_database.dart';
import '../domain/editor_state.dart';
import '../interaction/interaction_controller.dart';
import '../rendering/avatar_image_cache.dart';
import '../rendering/relation_canvas_painter.dart';
import '../rendering/scene_render_cache.dart';

/// Isolated pure-Canvas interaction surface for Relation Studio 2.0.
///
/// Forwards all pointer/wheel events to [interactionController], accepts
/// character drops from [CharacterLibraryPanel], owns and deterministically
/// disposes native [PainterTextCache] resources across rebuilds, and repaints
/// solely via [renderNotifier] + [avatarCache] with zero Widget tree rebuilds
/// during pan, pinch-zoom, node dragging, or marquee box selection.
class RelationCanvasSurface extends StatefulWidget {
  final ValueNotifier<CanvasRenderState> renderNotifier;
  final InteractionController interactionController;
  final AvatarImageCache? avatarCache;
  final void Function(Character character, Offset worldPos)? onCharacterDropped;

  /// Called on every pointer down, before the interaction is handled. The
  /// canvas does not take keyboard focus by itself.
  final VoidCallback? onPointerDown;
  final VoidCallback? onWidgetBuild;
  final VoidCallback? onCanvasPaint;

  const RelationCanvasSurface({
    super.key,
    required this.renderNotifier,
    required this.interactionController,
    this.avatarCache,
    this.onCharacterDropped,
    this.onPointerDown,
    this.onWidgetBuild,
    this.onCanvasPaint,
  });

  @override
  State<RelationCanvasSurface> createState() => _RelationCanvasSurfaceState();
}

class _RelationCanvasSurfaceState extends State<RelationCanvasSurface> {
  final PainterTextCache _textCache = PainterTextCache();
  final SceneGeometryCache _geometryCache = SceneGeometryCache();

  @override
  void dispose() {
    _textCache.dispose();
    _geometryCache.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.onWidgetBuild?.call();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DragTarget<Character>(
      onWillAcceptWithDetails: (details) {
        final state = widget.renderNotifier.value;
        return !state.document.isWorldLocked && !state.session.isReadOnly;
      },
      onAcceptWithDetails: (details) {
        final renderObj = context.findRenderObject();
        if (renderObj is! RenderBox) return;
        final localPos = renderObj.globalToLocal(details.offset);
        final worldPos = widget.renderNotifier.value.viewport.screenToWorld(
          localPos,
        );
        widget.onCharacterDropped?.call(details.data, worldPos);
      },
      builder: (context, candidateData, _) {
        final isDragHovering = candidateData.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPressStart: (details) => widget.interactionController
              .handleLongPressAt(details.localPosition),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              widget.onPointerDown?.call();
              widget.interactionController.onPointerDown(event);
            },
            onPointerMove: widget.interactionController.onPointerMove,
            onPointerUp: widget.interactionController.onPointerUp,
            onPointerCancel: widget.interactionController.onPointerCancel,
            onPointerSignal: widget.interactionController.onPointerSignal,
            child: MouseRegion(
              cursor: SystemMouseCursors.basic,
              onHover: widget.interactionController.onPointerHover,
              onExit: (_) => widget.interactionController.onPointerExit(),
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
                        renderListenable: widget.renderNotifier,
                        avatarCache: widget.avatarCache,
                        isDark: isDark,
                        onPaint: widget.onCanvasPaint,
                        textCache: _textCache,
                        geometryCache: _geometryCache,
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
